// =============================================================================
// basic-load.js — Teste de carga básico com k6
// =============================================================================
// k6 é uma ferramenta de load testing moderna escrita em Go.
// Os scripts são escritos em JavaScript.
//
// Uso:
//   k6 run basic-load.js
//   k6 run --vus 50 --duration 5m basic-load.js
// =============================================================================

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

// =============================================================================
// Métricas customizadas
// =============================================================================
const ordersCreated = new Counter('orders_created');
const errorRate = new Rate('error_rate');
const orderCreationDuration = new Trend('order_creation_duration', true);

// =============================================================================
// Configuração do teste
// =============================================================================
export const options = {
  // Estágios de carga — simula rampa de subida e descida
  stages: [
    { duration: '30s', target: 5  },   // Aquecimento: 0 → 5 usuários em 30s
    { duration: '1m',  target: 10 },   // Carga normal: 10 usuários por 1 minuto
    { duration: '30s', target: 20 },   // Pico: 20 usuários em 30s
    { duration: '1m',  target: 20 },   // Sustenta o pico por 1 minuto
    { duration: '30s', target: 0  },   // Resfriamento: 20 → 0 usuários
  ],

  // Thresholds — o teste falha se estes limites forem ultrapassados
  thresholds: {
    // 95% das requisições devem completar em menos de 500ms
    'http_req_duration': ['p(95)<500'],
    // Taxa de erro deve ser menor que 1%
    'error_rate': ['rate<0.01'],
    // Duração de criação de pedido deve ser menor que 1s
    'order_creation_duration': ['p(95)<1000'],
  },
};

// URL base da API
const BASE_URL = __ENV.BASE_URL || 'http://api.lab.local';

// =============================================================================
// Funções auxiliares
// =============================================================================
function randomInt(min, max) {
  return Math.floor(Math.random() * (max - min + 1)) + min;
}

function createOrder() {
  const payload = JSON.stringify({
    customer_id: randomInt(1, 1000),
    product_id: randomInt(1, 100),
    quantity: randomInt(1, 10),
  });

  const params = {
    headers: {
      'Content-Type': 'application/json',
      'X-Test-Run': 'k6-basic-load',
    },
  };

  const start = Date.now();
  const response = http.post(`${BASE_URL}/api/orders`, payload, params);
  const duration = Date.now() - start;

  orderCreationDuration.add(duration);

  const success = check(response, {
    'status é 201': (r) => r.status === 201,
    'resposta tem id': (r) => {
      try {
        return JSON.parse(r.body).id !== undefined;
      } catch {
        return false;
      }
    },
  });

  if (success) {
    ordersCreated.add(1);
  } else {
    errorRate.add(1);
    console.error(`Erro ao criar pedido: ${response.status} - ${response.body}`);
  }

  return success;
}

function listOrders() {
  const response = http.get(`${BASE_URL}/api/orders`);

  check(response, {
    'status é 200': (r) => r.status === 200,
    'resposta tem data': (r) => {
      try {
        return JSON.parse(r.body).data !== undefined;
      } catch {
        return false;
      }
    },
  });

  errorRate.add(response.status !== 200 ? 1 : 0);
}

function checkHealth() {
  const response = http.get(`${BASE_URL}/health`);
  check(response, {
    'health check OK': (r) => r.status === 200,
  });
}

// =============================================================================
// Função principal — executada por cada usuário virtual
// =============================================================================
export default function () {
  // Simula comportamento realista de um usuário
  const scenario = Math.random();

  if (scenario < 0.3) {
    // 30% das vezes: cria um pedido
    createOrder();
  } else if (scenario < 0.8) {
    // 50% das vezes: lista pedidos
    listOrders();
  } else {
    // 20% das vezes: verifica health
    checkHealth();
  }

  // Pausa entre requisições (simula usuário real)
  sleep(Math.random() * 2 + 0.5); // 0.5 a 2.5 segundos
}

// =============================================================================
// Hooks de ciclo de vida
// =============================================================================
export function setup() {
  console.log(`Iniciando teste de carga contra: ${BASE_URL}`);

  // Verifica se a API está disponível
  const response = http.get(`${BASE_URL}/health`);
  if (response.status !== 200) {
    throw new Error(`API não está disponível: ${response.status}`);
  }

  console.log('API disponível, iniciando teste...');
}

export function teardown(data) {
  console.log('Teste concluído!');
  console.log(`Pedidos criados: ${ordersCreated.count}`);
}
