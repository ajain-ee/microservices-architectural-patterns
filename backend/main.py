import random
import os
from contextlib import asynccontextmanager
from datetime import datetime
from typing import Optional

from fastapi import FastAPI, HTTPException, Request, Depends
from fastapi.responses import JSONResponse
from fastapi_limiter import FastAPILimiter
from fastapi_limiter.depends import RateLimiter
from loguru import logger
from opentelemetry import trace
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from opentelemetry.sdk.resources import SERVICE_NAME, Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from pydantic import BaseModel
from pydantic_settings import BaseSettings
from sqlalchemy import Column, Integer, String, DateTime, select
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession, async_sessionmaker
from sqlalchemy.orm import declarative_base
import redis.asyncio as redis


# Settings
class Settings(BaseSettings):
    database_url: str = "postgresql+asyncpg://backend_user:backend_pass@postgres-backend:5432/backend_db"
    redis_url: str = "redis://redis:6379"
    otlp_endpoint: str = os.getenv("OTEL_EXPORTER_OTLP_ENDPOINT", "http://jaeger-collector:4317")
    log_file: str = "/var/log/backend.log"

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

# Database setup
Base = declarative_base()


class ResponseLog(Base):
    __tablename__ = "response_logs"

    id = Column(Integer, primary_key=True, index=True)
    timestamp = Column(DateTime, default=datetime.utcnow)
    fail_chance = Column(Integer)
    status = Column(String)
    message = Column(String)


# Create async engine
engine = create_async_engine(settings.database_url, echo=True, future=True)
async_session_maker = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)


# Pydantic models
class BackendResponse(BaseModel):
    message: str
    timestamp: str
    fail_chance: int


# OpenTelemetry setup
def setup_tracing():
    resource = Resource(attributes={SERVICE_NAME: "backend-service"})
    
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


# Lifespan context manager
@asynccontextmanager
async def lifespan(app: FastAPI):
    # Startup
    logger.info("Starting backend service...")
    
    # Create database tables
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    
    # Initialize rate limiter
    redis_connection = redis.from_url(settings.redis_url, encoding="utf-8", decode_responses=True)
    await FastAPILimiter.init(redis_connection)
    
    logger.info("Backend service started successfully")
    
    yield
    
    # Shutdown
    logger.info("Shutting down backend service...")
    await FastAPILimiter.close()
    await engine.dispose()


# FastAPI app
app = FastAPI(
    title="Backend Service",
    description="Backend microservice with circuit breaker pattern",
    version="1.0.0",
    lifespan=lifespan,
)

# Instrument FastAPI with OpenTelemetry
FastAPIInstrumentor.instrument_app(app)

# Get tracer
tracer = trace.get_tracer(__name__)


@app.get("/health")
async def health_check():
    """Health check endpoint"""
    return {"status": "healthy", "service": "backend"}


@app.get(
    "/api/backend",
    response_model=BackendResponse,
    dependencies=[Depends(RateLimiter(times=10, seconds=60))],
)
async def backend_endpoint(fail_chance: int = 0, request: Request = None):
    """
    Backend endpoint that simulates failures based on fail_chance parameter.
    
    Args:
        fail_chance: Integer between 0-100 representing failure probability
    
    Returns:
        JSON response with message and metadata
    
    Raises:
        HTTPException: 500 error based on fail_chance probability
    """
    with tracer.start_as_current_span("backend-request") as span:
        span.set_attribute("fail_chance", fail_chance)
        
        logger.info(f"Received request with fail_chance={fail_chance}")
        
        # Simulate failure based on fail_chance
        should_fail = random.randint(1, 100) <= fail_chance
        
        timestamp = datetime.utcnow().isoformat()
        
        if should_fail:
            span.set_attribute("status", "failed")
            logger.error(f"Simulated failure for fail_chance={fail_chance}")
            
            # Log to database
            async with async_session_maker() as session:
                log_entry = ResponseLog(
                    fail_chance=fail_chance,
                    status="failed",
                    message="Simulated failure",
                )
                session.add(log_entry)
                await session.commit()
            
            raise HTTPException(status_code=500, detail="Simulated backend failure")
        
        span.set_attribute("status", "success")
        logger.info(f"Successful response for fail_chance={fail_chance}")
        
        # Log to database
        async with async_session_maker() as session:
            log_entry = ResponseLog(
                fail_chance=fail_chance,
                status="success",
                message="Backend response: OK",
            )
            session.add(log_entry)
            await session.commit()
        
        return BackendResponse(
            message="Backend response: OK",
            timestamp=timestamp,
            fail_chance=fail_chance,
        )


@app.get("/api/backend/logs")
async def get_logs(limit: int = 10):
    """Get recent response logs"""
    with tracer.start_as_current_span("get-logs"):
        async with async_session_maker() as session:
            result = await session.execute(
                select(ResponseLog)
                .order_by(ResponseLog.timestamp.desc())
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
                        "message": log.message,
                    }
                    for log in logs
                ]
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
    uvicorn.run(app, host="0.0.0.0", port=8081)

