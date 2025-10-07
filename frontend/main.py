import os
from contextlib import asynccontextmanager
from datetime import datetime, timedelta
from typing import Optional

import httpx
from fastapi import FastAPI, HTTPException, Depends, Request, status
from fastapi.responses import JSONResponse
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from fastapi_limiter import FastAPILimiter
from fastapi_limiter.depends import RateLimiter
from jose import JWTError, jwt
from loguru import logger
from opentelemetry import trace
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from opentelemetry.sdk.resources import SERVICE_NAME, Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from passlib.context import CryptContext
from pybreaker import CircuitBreaker, CircuitBreakerError
from pydantic import BaseModel
from pydantic_settings import BaseSettings
from sqlalchemy import Column, Integer, String, DateTime, select
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession, async_sessionmaker
from sqlalchemy.orm import declarative_base
from tenacity import retry, stop_after_attempt, wait_exponential, retry_if_exception_type
import redis.asyncio as redis


# Settings
class Settings(BaseSettings):
    database_url: str = "postgresql+asyncpg://frontend_user:frontend_pass@postgres-frontend:5432/frontend_db"
    redis_url: str = "redis://redis:6379"
    backend_url: str = "http://backend-service:8081"
    otlp_endpoint: str = os.getenv("OTEL_EXPORTER_OTLP_ENDPOINT", "http://jaeger-collector:4317")
    jwt_secret_key: str = os.getenv("JWT_SECRET_KEY", "your-secret-key-change-in-production")
    jwt_algorithm: str = "HS256"
    jwt_expiration_minutes: int = 30
    log_file: str = "/var/log/frontend.log"

    class Config:
        env_file = ".env"


settings = Settings()

# Logging setup
logger.add(
    settings.log_file,
    rotation="10 MB",
    retention="7 days",
    level="INFO",
    format="{time:YYYY-MM-DD HH:mm:ss} | {level} | {name}:{function}:{line} | {message}",
    serialize=True,
)

# Password hashing
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")

# Database setup
Base = declarative_base()


class RequestLog(Base):
    __tablename__ = "request_logs"

    id = Column(Integer, primary_key=True, index=True)
    timestamp = Column(DateTime, default=datetime.utcnow)
    fail_chance = Column(Integer)
    status = Column(String)
    backend_response = Column(String, nullable=True)
    circuit_breaker_state = Column(String)


# Create async engine
engine = create_async_engine(settings.database_url, echo=True, future=True)
async_session_maker = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)


# Pydantic models
class TokenRequest(BaseModel):
    username: str
    password: str


class TokenResponse(BaseModel):
    access_token: str
    token_type: str
    expires_in: int


class FrontendResponse(BaseModel):
    message: str
    timestamp: str
    backend_data: Optional[dict] = None
    circuit_breaker_state: str
    fail_chance: int


# OpenTelemetry setup
def setup_tracing():
    resource = Resource(attributes={SERVICE_NAME: "frontend-service"})
    
    # OTLP exporter - sends traces to Jaeger via OTLP protocol
    otlp_exporter = OTLPSpanExporter(
        endpoint=settings.otlp_endpoint,
        insecure=True,  # Use insecure for local development
    )
    
    provider = TracerProvider(resource=resource)
    processor = BatchSpanProcessor(otlp_exporter)
    provider.add_span_processor(processor)
    trace.set_tracer_provider(provider)


setup_tracing()

# Circuit Breaker setup
backend_circuit_breaker = CircuitBreaker(
    fail_max=5,
    reset_timeout=10,
    exclude=[httpx.HTTPStatusError],
    name="backend-circuit-breaker"
)

# Add listener for circuit breaker state changes
def on_circuit_breaker_state_change(old_state, new_state):
    logger.warning(f"Circuit breaker state changed from {old_state} to {new_state}")


backend_circuit_breaker.add_listener(on_circuit_breaker_state_change)

# HTTP client
http_client: Optional[httpx.AsyncClient] = None

# Security
security = HTTPBearer()


# Lifespan context manager
@asynccontextmanager
async def lifespan(app: FastAPI):
    # Startup
    global http_client
    logger.info("Starting frontend service...")
    
    # Create database tables
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    
    # Initialize rate limiter
    redis_connection = redis.from_url(settings.redis_url, encoding="utf-8", decode_responses=True)
    await FastAPILimiter.init(redis_connection)
    
    # Initialize HTTP client
    http_client = httpx.AsyncClient(timeout=30.0, http2=True)
    
    logger.info("Frontend service started successfully")
    
    yield
    
    # Shutdown
    logger.info("Shutting down frontend service...")
    await FastAPILimiter.close()
    if http_client:
        await http_client.aclose()
    await engine.dispose()


# FastAPI app
app = FastAPI(
    title="Frontend Service",
    description="Frontend microservice with circuit breaker and JWT auth",
    version="1.0.0",
    lifespan=lifespan,
)

# Instrument FastAPI with OpenTelemetry
FastAPIInstrumentor.instrument_app(app)

# Get tracer
tracer = trace.get_tracer(__name__)


# JWT functions
def create_access_token(data: dict) -> str:
    """Create JWT access token"""
    to_encode = data.copy()
    expire = datetime.utcnow() + timedelta(minutes=settings.jwt_expiration_minutes)
    to_encode.update({"exp": expire})
    encoded_jwt = jwt.encode(to_encode, settings.jwt_secret_key, algorithm=settings.jwt_algorithm)
    return encoded_jwt


def verify_token(credentials: HTTPAuthorizationCredentials = Depends(security)) -> dict:
    """Verify JWT token"""
    try:
        payload = jwt.decode(
            credentials.credentials,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm]
        )
        username: str = payload.get("sub")
        if username is None:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid authentication credentials",
            )
        return payload
    except JWTError as e:
        logger.error(f"JWT verification failed: {e}")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid authentication credentials",
        )


# Retry decorator for backend calls
@retry(
    stop=stop_after_attempt(3),
    wait=wait_exponential(multiplier=1, min=1, max=10),
    retry=retry_if_exception_type((httpx.HTTPError, httpx.TimeoutException)),
    reraise=True,
)
async def call_backend_with_retry(fail_chance: int) -> dict:
    """Call backend service with retry logic"""
    logger.info(f"Calling backend with fail_chance={fail_chance}")
    
    response = await http_client.get(
        f"{settings.backend_url}/api/backend",
        params={"fail_chance": fail_chance},
    )
    response.raise_for_status()
    return response.json()


@app.get("/health")
async def health_check():
    """Health check endpoint"""
    return {
        "status": "healthy",
        "service": "frontend",
        "circuit_breaker_state": backend_circuit_breaker.current_state,
    }


@app.post("/auth/token", response_model=TokenResponse)
async def login(token_request: TokenRequest):
    """
    Generate JWT token for authentication.
    
    For demo purposes, accepts any username/password combination.
    In production, this should validate against a user database.
    """
    with tracer.start_as_current_span("generate-token") as span:
        span.set_attribute("username", token_request.username)
        
        logger.info(f"Token request for user: {token_request.username}")
        
        # For demo purposes, accept any username/password
        # In production, validate against database
        access_token = create_access_token(data={"sub": token_request.username})
        
        return TokenResponse(
            access_token=access_token,
            token_type="bearer",
            expires_in=settings.jwt_expiration_minutes * 60,
        )


@app.get(
    "/api/frontend",
    response_model=FrontendResponse,
    dependencies=[Depends(RateLimiter(times=20, seconds=60))],
)
async def frontend_endpoint(
    fail_chance: int = 0,
    request: Request = None,
    token_data: dict = Depends(verify_token),
):
    """
    Frontend endpoint that calls backend service with circuit breaker pattern.
    
    Requires JWT authentication via Bearer token.
    
    Args:
        fail_chance: Integer between 0-100 representing failure probability
        token_data: JWT token data (injected by dependency)
    
    Returns:
        JSON response with backend data and circuit breaker state
    """
    with tracer.start_as_current_span("frontend-request") as span:
        span.set_attribute("fail_chance", fail_chance)
        span.set_attribute("username", token_data.get("sub"))
        
        logger.info(
            f"Received request from user={token_data.get('sub')} with fail_chance={fail_chance}"
        )
        
        timestamp = datetime.utcnow().isoformat()
        backend_data = None
        status_result = "success"
        
        try:
            # Call backend with circuit breaker and retry
            backend_data = backend_circuit_breaker.call(
                call_backend_with_retry,
                fail_chance,
            )
            
            span.set_attribute("backend_call", "success")
            logger.info("Backend call successful")
            
        except CircuitBreakerError as e:
            span.set_attribute("backend_call", "circuit_breaker_open")
            status_result = "circuit_breaker_open"
            logger.warning(f"Circuit breaker is open: {e}")
            
        except httpx.HTTPStatusError as e:
            span.set_attribute("backend_call", "http_error")
            status_result = "backend_error"
            logger.error(f"Backend returned error: {e.response.status_code}")
            
        except Exception as e:
            span.set_attribute("backend_call", "error")
            status_result = "error"
            logger.error(f"Unexpected error calling backend: {e}", exc_info=True)
        
        # Log to database
        async with async_session_maker() as session:
            log_entry = RequestLog(
                fail_chance=fail_chance,
                status=status_result,
                backend_response=str(backend_data) if backend_data else None,
                circuit_breaker_state=backend_circuit_breaker.current_state,
            )
            session.add(log_entry)
            await session.commit()
        
        message = "Frontend processed request"
        if status_result == "circuit_breaker_open":
            message = "Circuit breaker is open - backend unavailable"
        elif status_result == "backend_error":
            message = "Backend returned error"
        elif status_result == "error":
            message = "Error processing request"
        
        return FrontendResponse(
            message=message,
            timestamp=timestamp,
            backend_data=backend_data,
            circuit_breaker_state=backend_circuit_breaker.current_state,
            fail_chance=fail_chance,
        )


@app.get("/api/frontend/logs")
async def get_logs(
    limit: int = 10,
    token_data: dict = Depends(verify_token),
):
    """Get recent request logs (requires authentication)"""
    with tracer.start_as_current_span("get-logs"):
        async with async_session_maker() as session:
            result = await session.execute(
                select(RequestLog)
                .order_by(RequestLog.timestamp.desc())
                .limit(limit)
            )
            logs = result.scalars().all()
            
            return {
                "logs": [
                    {
                        "id": log.id,
                        "timestamp": log.timestamp.isoformat(),
                        "fail_chance": log.fail_chance,
                        "status": log.status,
                        "backend_response": log.backend_response,
                        "circuit_breaker_state": log.circuit_breaker_state,
                    }
                    for log in logs
                ]
            }


@app.get("/api/frontend/circuit-breaker-stats")
async def get_circuit_breaker_stats(token_data: dict = Depends(verify_token)):
    """Get circuit breaker statistics (requires authentication)"""
    return {
        "state": backend_circuit_breaker.current_state,
        "fail_counter": backend_circuit_breaker.fail_counter,
        "fail_max": backend_circuit_breaker.fail_max,
        "reset_timeout": backend_circuit_breaker.reset_timeout,
    }


@app.exception_handler(Exception)
async def global_exception_handler(request: Request, exc: Exception):
    """Global exception handler"""
    logger.error(f"Unhandled exception: {exc}", exc_info=True)
    return JSONResponse(
        status_code=500,
        content={"detail": "Internal server error"},
    )


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8080)

