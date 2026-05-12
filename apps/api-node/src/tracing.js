// =============================================================================
// tracing.js — Configuração do OpenTelemetry para a API Node.js
// =============================================================================
// IMPORTANTE: Este arquivo deve ser importado ANTES de qualquer outro módulo.
// Ele inicializa o SDK do OpenTelemetry que instrumenta automaticamente
// bibliotecas como Express, pg, redis, amqplib, etc.
//
// Fluxo de telemetria:
// App → OTel SDK → OTel Collector → Jaeger (traces)
//                                 → Prometheus (métricas)
//                                 → Loki (logs)
// =============================================================================

'use strict';

const { NodeSDK } = require('@opentelemetry/sdk-node');
const { getNodeAutoInstrumentations } = require('@opentelemetry/auto-instrumentations-node');
const { OTLPTraceExporter } = require('@opentelemetry/exporter-trace-otlp-http');
const { OTLPMetricExporter } = require('@opentelemetry/exporter-metrics-otlp-http');
const { Resource } = require('@opentelemetry/resources');
const { SemanticResourceAttributes } = require('@opentelemetry/semantic-conventions');
const { PeriodicExportingMetricReader } = require('@opentelemetry/sdk-metrics');

// Endereço do OTel Collector (configurado via variável de ambiente)
const OTEL_ENDPOINT = process.env.OTEL_EXPORTER_OTLP_ENDPOINT || 'http://otel-collector.monitoring.svc.cluster.local:4318';

// Inicializa o SDK do OpenTelemetry
const sdk = new NodeSDK({
  // Identifica este serviço nos traces e métricas
  resource: new Resource({
    [SemanticResourceAttributes.SERVICE_NAME]: process.env.SERVICE_NAME || 'api-node',
    [SemanticResourceAttributes.SERVICE_VERSION]: process.env.SERVICE_VERSION || '1.0.0',
    [SemanticResourceAttributes.DEPLOYMENT_ENVIRONMENT]: process.env.ENVIRONMENT || 'lab',
    // Atributos do Kubernetes (injetados pelo OTel Collector via k8sattributes)
    'k8s.namespace': process.env.K8S_NAMESPACE || 'apps',
    'k8s.pod.name': process.env.K8S_POD_NAME || 'unknown',
  }),

  // Exportador de traces — envia para o OTel Collector via HTTP
  traceExporter: new OTLPTraceExporter({
    url: `${OTEL_ENDPOINT}/v1/traces`,
  }),

  // Exportador de métricas — envia para o OTel Collector via HTTP
  metricReader: new PeriodicExportingMetricReader({
    exporter: new OTLPMetricExporter({
      url: `${OTEL_ENDPOINT}/v1/metrics`,
    }),
    // Exporta métricas a cada 30 segundos
    exportIntervalMillis: 30000,
  }),

  // Auto-instrumentação — instrumenta automaticamente:
  // - HTTP/HTTPS (requisições de entrada e saída)
  // - Express (rotas e middlewares)
  // - PostgreSQL (queries)
  // - Redis (comandos)
  // - AMQP (mensagens RabbitMQ)
  instrumentations: [
    getNodeAutoInstrumentations({
      // Desabilita instrumentação de fs (muito verboso)
      '@opentelemetry/instrumentation-fs': { enabled: false },
      // Configura a instrumentação HTTP
      '@opentelemetry/instrumentation-http': {
        // Ignora health checks nos traces (reduz ruído)
        ignoreIncomingRequestHook: (req) => {
          return req.url === '/health' || req.url === '/ready';
        },
      },
    }),
  ],
});

// Inicia o SDK
sdk.start();

// Graceful shutdown — garante que todos os dados sejam exportados antes de encerrar
process.on('SIGTERM', () => {
  sdk.shutdown()
    .then(() => console.log('OpenTelemetry SDK encerrado'))
    .catch((error) => console.error('Erro ao encerrar OTel SDK', error))
    .finally(() => process.exit(0));
});

console.log(`OpenTelemetry inicializado. Exportando para: ${OTEL_ENDPOINT}`);
