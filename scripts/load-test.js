import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

// Custom metrics
const errorRate = new Rate('error_rate');
const responseTime = new Trend('response_time');

// Test configuration - will be overridden by command line --stage parameter
export const options = {
  stages: [
    { duration: '30s', target: 10 }, // Default stage
  ],
  thresholds: {
    http_req_duration: ['p(95)<2000'], // 95% of requests should be below 2s
    http_req_failed: ['rate<0.1'], // Error rate should be less than 10%
    error_rate: ['rate<0.1'], // Custom error rate threshold
  },
};

// Global variables
const BASE_URL = __ENV.BASE_URL || 'http://localhost:8080';
const TOKEN = __ENV.TOKEN;
const FAIL_CHANCE = __ENV.FAIL_CHANCE || '20';

export function setup() {
  // Generate JWT token
  console.log('Generating JWT token...');
  console.log(`Using BASE_URL: ${BASE_URL}`);
  
  const tokenResponse = http.post(`${BASE_URL}/auth/token`, JSON.stringify({
    username: 'testuser',
    password: 'password'
  }), {
    headers: { 'Content-Type': 'application/json' },
  });

  console.log(`Token response status: ${tokenResponse.status}`);
  console.log(`Token response body: ${tokenResponse.body}`);

  if (tokenResponse.status !== 200) {
    console.error('Failed to get token. Status:', tokenResponse.status);
    console.error('Response body:', tokenResponse.body);
    return null;
  }

  const token = tokenResponse.json('access_token');
  if (!token) {
    console.error('No access_token in response:', tokenResponse.json());
    return null;
  }
  
  console.log('Token obtained successfully!');
  return token;
}

export default function(data) {
  if (!data) {
    console.error('No token available, skipping test');
    return;
  }

  const headers = {
    'Authorization': `Bearer ${data}`,
    'Content-Type': 'application/json',
  };

  // Make request to frontend API
  const response = http.get(`${BASE_URL}/api/frontend?fail_chance=${FAIL_CHANCE}`, {
    headers: headers,
  });

  // Record custom metrics
  errorRate.add(response.status >= 400);
  responseTime.add(response.timings.duration);

  // Check response
  const success = check(response, {
    'status is 200 or 503': (r) => r.status === 200 || r.status === 503,
    'response time < 5s': (r) => r.timings.duration < 5000,
    'has response body': (r) => r.body && r.body.length > 0,
  });

  // Log circuit breaker responses
  if (response.status === 503) {
    console.log(`Circuit breaker triggered: ${response.body}`);
  }

  sleep(0.1); // Small delay between requests
}

export function teardown(data) {
  if (!data) {
    return;
  }

  console.log('Checking circuit breaker statistics...');
  const statsResponse = http.get(`${BASE_URL}/api/frontend/circuit-breaker-stats`, {
    headers: { 'Authorization': `Bearer ${data}` },
  });

  if (statsResponse.status === 200) {
    console.log('Circuit Breaker Stats:', JSON.stringify(statsResponse.json(), null, 2));
  }
}
