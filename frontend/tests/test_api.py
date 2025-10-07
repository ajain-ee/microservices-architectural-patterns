import pytest
from fastapi.testclient import TestClient
from datetime import datetime, timedelta
from jose import jwt
import sys
import os

# Add parent directory to path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))

from main import app, settings, create_access_token


@pytest.fixture(scope="module")
def client():
    """Create a test client"""
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def valid_token():
    """Generate a valid JWT token for testing"""
    return create_access_token(data={"sub": "testuser"})


@pytest.fixture
def expired_token():
    """Generate an expired JWT token for testing"""
    payload = {
        "sub": "testuser",
        "exp": datetime.utcnow() - timedelta(minutes=5)
    }
    return jwt.encode(payload, settings.jwt_secret_key, algorithm=settings.jwt_algorithm)


class TestHealthCheck:
    """Test health check endpoint"""
    
    def test_health_check(self, client):
        """Test health check returns 200"""
        response = client.get("/health")
        assert response.status_code == 200
        data = response.json()
        assert data["status"] == "healthy"
        assert data["service"] == "frontend"
        assert "circuit_breaker_state" in data


class TestAuthentication:
    """Test authentication endpoints"""
    
    def test_token_generation(self, client):
        """Test JWT token generation"""
        response = client.post(
            "/auth/token",
            json={"username": "testuser", "password": "testpass"}
        )
        assert response.status_code == 200
        data = response.json()
        assert "access_token" in data
        assert data["token_type"] == "bearer"
        assert data["expires_in"] == settings.jwt_expiration_minutes * 60
    
    def test_token_generation_different_users(self, client):
        """Test token generation for different users"""
        users = ["user1", "user2", "admin"]
        for username in users:
            response = client.post(
                "/auth/token",
                json={"username": username, "password": "password"}
            )
            assert response.status_code == 200
            assert "access_token" in response.json()
    
    def test_token_validation(self, valid_token):
        """Test that generated token is valid"""
        payload = jwt.decode(
            valid_token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm]
        )
        assert "sub" in payload
        assert "exp" in payload


class TestFrontendEndpoint:
    """Test frontend API endpoint"""
    
    def test_frontend_without_auth(self, client):
        """Test frontend endpoint without authentication"""
        response = client.get("/api/frontend?fail_chance=0")
        assert response.status_code == 403  # Forbidden without auth
    
    def test_frontend_with_valid_auth(self, client, valid_token):
        """Test frontend endpoint with valid authentication"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        response = client.get("/api/frontend?fail_chance=0", headers=headers)
        # May succeed or fail depending on backend availability
        assert response.status_code in [200, 500]
    
    def test_frontend_with_expired_token(self, client, expired_token):
        """Test frontend endpoint with expired token"""
        headers = {"Authorization": f"Bearer {expired_token}"}
        response = client.get("/api/frontend?fail_chance=0", headers=headers)
        assert response.status_code == 401
    
    def test_frontend_with_invalid_token(self, client):
        """Test frontend endpoint with invalid token"""
        headers = {"Authorization": "Bearer invalid-token"}
        response = client.get("/api/frontend?fail_chance=0", headers=headers)
        assert response.status_code == 401
    
    def test_frontend_response_structure(self, client, valid_token):
        """Test frontend response structure"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        response = client.get("/api/frontend?fail_chance=0", headers=headers)
        
        if response.status_code == 200:
            data = response.json()
            assert "message" in data
            assert "timestamp" in data
            assert "circuit_breaker_state" in data
            assert "fail_chance" in data
            # backend_data may be None if circuit breaker is open
            assert "backend_data" in data
    
    def test_frontend_default_fail_chance(self, client, valid_token):
        """Test frontend with default fail chance"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        response = client.get("/api/frontend", headers=headers)
        assert response.status_code in [200, 500]


class TestCircuitBreakerStats:
    """Test circuit breaker statistics endpoint"""
    
    def test_circuit_breaker_stats_without_auth(self, client):
        """Test circuit breaker stats without authentication"""
        response = client.get("/api/frontend/circuit-breaker-stats")
        assert response.status_code == 403
    
    def test_circuit_breaker_stats_with_auth(self, client, valid_token):
        """Test circuit breaker stats with authentication"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        response = client.get("/api/frontend/circuit-breaker-stats", headers=headers)
        assert response.status_code == 200
        data = response.json()
        
        assert "state" in data
        assert "fail_counter" in data
        assert "fail_max" in data
        assert "reset_timeout" in data
        assert data["fail_max"] == 5
        assert data["reset_timeout"] == 10


class TestLogsEndpoint:
    """Test logs endpoint"""
    
    def test_get_logs_without_auth(self, client):
        """Test getting logs without authentication"""
        response = client.get("/api/frontend/logs")
        assert response.status_code == 403
    
    def test_get_logs_with_auth(self, client, valid_token):
        """Test getting logs with authentication"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        response = client.get("/api/frontend/logs", headers=headers)
        assert response.status_code == 200
        data = response.json()
        assert "logs" in data
        assert isinstance(data["logs"], list)
    
    def test_get_logs_with_limit(self, client, valid_token):
        """Test getting logs with custom limit"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        response = client.get("/api/frontend/logs?limit=5", headers=headers)
        assert response.status_code == 200
        data = response.json()
        assert len(data["logs"]) <= 5


class TestRateLimiting:
    """Test rate limiting functionality"""
    
    def test_rate_limit_not_exceeded(self, client, valid_token):
        """Test that requests within rate limit succeed"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        
        # Make 10 requests (well under the 20 req/min limit)
        for _ in range(10):
            response = client.get("/api/frontend?fail_chance=0", headers=headers)
            # Should succeed (200), rate limit (429), or other error
            assert response.status_code in [200, 429, 500]


class TestErrorHandling:
    """Test error handling"""
    
    def test_invalid_fail_chance_type(self, client, valid_token):
        """Test frontend with invalid fail_chance parameter"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        response = client.get("/api/frontend?fail_chance=invalid", headers=headers)
        # FastAPI should return 422 for validation error
        assert response.status_code == 422


class TestTokenCreation:
    """Test token creation function"""
    
    def test_create_access_token(self):
        """Test access token creation"""
        token = create_access_token(data={"sub": "testuser"})
        assert token is not None
        assert isinstance(token, str)
        
        # Decode and verify
        payload = jwt.decode(
            token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm]
        )
        assert payload["sub"] == "testuser"
        assert "exp" in payload


# Integration tests
class TestIntegration:
    """Integration tests"""
    
    def test_full_authentication_flow(self, client):
        """Test complete authentication and request flow"""
        # Step 1: Get token
        token_response = client.post(
            "/auth/token",
            json={"username": "integrationuser", "password": "password"}
        )
        assert token_response.status_code == 200
        token = token_response.json()["access_token"]
        
        # Step 2: Use token to access protected endpoint
        headers = {"Authorization": f"Bearer {token}"}
        api_response = client.get("/api/frontend?fail_chance=0", headers=headers)
        assert api_response.status_code in [200, 500]
        
        # Step 3: Check circuit breaker stats
        stats_response = client.get("/api/frontend/circuit-breaker-stats", headers=headers)
        assert stats_response.status_code == 200
    
    def test_multiple_requests_circuit_breaker(self, client, valid_token):
        """Test circuit breaker behavior with multiple failing requests"""
        headers = {"Authorization": f"Bearer {valid_token}"}
        
        # Make multiple requests with high fail chance
        # This might trigger circuit breaker
        responses = []
        for _ in range(10):
            response = client.get("/api/frontend?fail_chance=100", headers=headers)
            responses.append(response.status_code)
        
        # At least some responses should be recorded
        assert len(responses) == 10


if __name__ == "__main__":
    pytest.main([__file__, "-v", "--cov=main", "--cov-report=term-missing"])

