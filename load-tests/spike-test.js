// =============================================================================
// spike-test.js — Teste de spike (pico repentino de tráfego)
// =============================================================================
// Simula um pico repentino de tráfego para testar:
// - Velocidade de scale-up do HPA/KEDA
// - Comportamento da aplicação sob carga extrema
// - Circuit breakers e rate limiting
// =============================================================================

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate } from 'k6/metrics';

const errorRate = new Rate('error_rate');

export const options = {
  stages: [
    { duration: '10s', target: 5   },  // Baseline normal
    { duration: '10s', target: 5   },  // Mantém baseline
    { duration: '5s',  target: 200 },  // SPIKE! 5s para 200 usuários
    { duration: '1m',  target: 200 },  // Sustenta o spike por 1 minuto
    { duration: '10s', target: 5   },  // Volta ao normal
    { duration: '30s', target: 5   },  // Observa recuperação
    { duration: '10s', target: 0   },  // Encerra
  ],

  thresholds: {
    // Durante o spike, aceitamos mais erros
    'error_rate': ['rate<0.10'],  // Máximo 10% de erro
    // Mas a latência não pode explodir demais
    'http_req_duration': ['p(99)<5000'],  // P99 < 5 segundos
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://api.lab.local';

export default function () {
  const response = http.get(`${BASE_URL}/api/orders`, {
    headers: { 'X-Test-Run': 'k6-spike-test' },
  });

  const success = check(response, {
    'status 200 ou 503': (r) => r.status === 200 || r.status === 503,
  });

  errorRate.add(!success ? 1 : 0);

  sleep(0.1); // Requisições rápidas para simular spike
}
