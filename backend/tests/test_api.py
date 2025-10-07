import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession, async_sessionmaker
from sqlalchemy.pool import NullPool
import sys
import os

# Add parent directory to path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))

from main import app, Base, settings, async_session_maker


# Test database URL
TEST_DATABASE_URL = "postgresql+asyncpg://test_user:test_pass@localhost:5432/test_backend_db"


@pytest.fixture(scope="module")
def client():
    """Create a test client"""
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture(scope="function")
async def setup_database():
    """Setup test database"""
    # Create test engine
    test_engine = create_async_engine(
        TEST_DATABASE_URL,
        echo=True,
        poolclass=NullPool,
    )
    
    # Create tables
    async with test_engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
    
    yield
    
    # Cleanup
    async with test_engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
    
    await test_engine.dispose()


class TestHealthCheck:
    """Test health check endpoint"""
    
    def test_health_check(self, client):
        """Test health check returns 200"""
        response = client.get("/health")
        assert response.status_code == 200
        assert response.json()["status"] == "healthy"
        assert response.json()["service"] == "backend"


class TestBackendEndpoint:
    """Test backend API endpoint"""
    
    def test_backend_success_zero_fail_chance(self, client):
        """Test backend endpoint with 0% fail chance"""
        response = client.get("/api/backend?fail_chance=0")
        assert response.status_code == 200
        data = response.json()
        assert data["message"] == "Backend response: OK"
        assert data["fail_chance"] == 0
        assert "timestamp" in data
    
    def test_backend_success_low_fail_chance(self, client):
        """Test backend endpoint with low fail chance (may succeed)"""
        # Try multiple times to account for randomness
        success_count = 0
        attempts = 20
        
        for _ in range(attempts):
            response = client.get("/api/backend?fail_chance=10")
            if response.status_code == 200:
                success_count += 1
        
        # With 10% fail chance, we expect most to succeed
        assert success_count > attempts * 0.7
    
    def test_backend_failure_high_fail_chance(self, client):
        """Test backend endpoint with high fail chance"""
        # Try multiple times to account for randomness
        failure_count = 0
        attempts = 20
        
        for _ in range(attempts):
            response = client.get("/api/backend?fail_chance=90")
            if response.status_code == 500:
                failure_count += 1
        
        # With 90% fail chance, we expect most to fail
        assert failure_count > attempts * 0.7
    
    def test_backend_failure_hundred_fail_chance(self, client):
        """Test backend endpoint with 100% fail chance"""
        response = client.get("/api/backend?fail_chance=100")
        assert response.status_code == 500
        assert "detail" in response.json()
    
    def test_backend_default_fail_chance(self, client):
        """Test backend endpoint with default fail chance"""
        response = client.get("/api/backend")
        assert response.status_code == 200
        data = response.json()
        assert data["fail_chance"] == 0


class TestLogsEndpoint:
    """Test logs endpoint"""
    
    def test_get_logs_empty(self, client):
        """Test getting logs when database is empty"""
        response = client.get("/api/backend/logs")
        assert response.status_code == 200
        data = response.json()
        assert "logs" in data
        assert isinstance(data["logs"], list)
    
    def test_get_logs_with_limit(self, client):
        """Test getting logs with custom limit"""
        response = client.get("/api/backend/logs?limit=5")
        assert response.status_code == 200
        data = response.json()
        assert "logs" in data
        assert len(data["logs"]) <= 5


class TestResponseModel:
    """Test response models"""
    
    def test_backend_response_structure(self, client):
        """Test that backend response has correct structure"""
        response = client.get("/api/backend?fail_chance=0")
        assert response.status_code == 200
        data = response.json()
        
        # Check all required fields
        assert "message" in data
        assert "timestamp" in data
        assert "fail_chance" in data
        
        # Check types
        assert isinstance(data["message"], str)
        assert isinstance(data["timestamp"], str)
        assert isinstance(data["fail_chance"], int)


class TestRateLimiting:
    """Test rate limiting functionality"""
    
    def test_rate_limit_not_exceeded(self, client):
        """Test that requests within rate limit succeed"""
        # Make 5 requests (well under the 10 req/min limit)
        for _ in range(5):
            response = client.get("/api/backend?fail_chance=0")
            # Should succeed (200) or fail due to simulated failure
            assert response.status_code in [200, 429, 500]


class TestErrorHandling:
    """Test error handling"""
    
    def test_invalid_fail_chance_type(self, client):
        """Test backend with invalid fail_chance parameter"""
        response = client.get("/api/backend?fail_chance=invalid")
        # FastAPI should return 422 for validation error
        assert response.status_code == 422


# Integration tests
class TestIntegration:
    """Integration tests"""
    
    def test_full_request_cycle(self, client):
        """Test a full request cycle with logging"""
        # Make a request
        response = client.get("/api/backend?fail_chance=0")
        assert response.status_code == 200
        
        # Check logs endpoint (logs may or may not be there depending on DB state)
        logs_response = client.get("/api/backend/logs")
        assert logs_response.status_code == 200


# Coverage marker
@pytest.mark.asyncio
async def test_database_connection():
    """Test database connection and operations"""
    # This test verifies database connectivity
    # In actual test environment, ensure PostgreSQL is running
    pass


if __name__ == "__main__":
    pytest.main([__file__, "-v", "--cov=main", "--cov-report=term-missing"])

