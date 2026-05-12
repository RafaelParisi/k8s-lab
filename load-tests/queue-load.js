// =============================================================================
// queue-load.js — Teste que enche a fila RabbitMQ para testar o KEDA
// =============================================================================
// Este teste cria muitos pedidos rapidamente para encher a fila RabbitMQ.
// O KEDA deve detectar o crescimento da fila e escalar os workers.
//
// Observe em tempo real:
//   watch kubectl get pods -n apps
//   watch kubectl get scaledobjects -n apps
// =============================================================================

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter } from 'k6/metrics';

const ordersCreated = new Counter('orders_created_for_queue');

export const options = {
  stages: [
    // Fase 1: Enche a fila rapidamente
    { duration: '30s', target: 50 },   // 50 usuários criando pedidos
    { duration: '2m',  target: 50 },   // Mantém por 2 minutos
    // Fase 2: Para de criar pedidos — observa os workers processando
    { duration: '30s', target: 0  },   // Para de criar pedidos
    // Fase 3: Aguarda fila esvaziar e workers escalarem para baixo
    { duration: '3m',  target: 0  },   // Aguarda scale-down
  ],

  thresholds: {
    'http_req_duration': ['p(95)<2000'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://api.lab.local';

export default function () {
  const payload = JSON.stringify({
    customer_id: Math.floor(Math.random() * 1000) + 1,
    product_id: Math.floor(Math.random() * 100) + 1,
    quantity: Math.floor(Math.random() * 5) + 1,
  });

  const response = http.post(`${BASE_URL}/api/orders`, payload, {
    headers: {
      'Content-Type': 'application/json',
      'X-Test-Run': 'k6-queue-load',
    },
  });

  if (check(response, { 'pedido criado': (r) => r.status === 201 })) {
    ordersCreated.add(1);
  }

  // Sem sleep — máxima taxa de criação de pedidos
  sleep(0.05);
}

export function setup() {
  console.log('='.repeat(60));
  console.log('TESTE DE FILA RABBITMQ + KEDA AUTOSCALING');
  console.log('='.repeat(60));
  console.log('');
  console.log('Observe em outro terminal:');
  console.log('  watch kubectl get pods -n apps');
  console.log('  watch kubectl get scaledobjects -n apps');
  console.log('  kubectl logs -n apps -l app=worker-python -f');
  console.log('');
  console.log('Acesse o RabbitMQ Management:');
  console.log('  http://rabbitmq.lab.local (admin/admin123)');
  console.log('');
}
