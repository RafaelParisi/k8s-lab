// =============================================================================
// index.js — API REST de exemplo com Express
// =============================================================================
// IMPORTANTE: tracing.js deve ser o primeiro import para instrumentar tudo
// =============================================================================

// Inicializa OpenTelemetry ANTES de qualquer outro import
require('./tracing');

'use strict';

const express = require('express');
const { Pool } = require('pg');
const { createClient } = require('redis');
const amqp = require('amqplib');
const client = require('prom-client');
const winston = require('winston');
const { v4: uuidv4 } = require('uuid');

// =============================================================================
// Logger estruturado (JSON) — facilita parsing no Loki
// =============================================================================
const logger = winston.createLogger({
  level: process.env.LOG_LEVEL || 'info',
  format: winston.format.combine(
    winston.format.timestamp(),
    winston.format.errors({ stack: true }),
    // Formato JSON para facilitar parsing no Loki/Grafana
    winston.format.json()
  ),
  defaultMeta: {
    service: 'api-node',
    version: '1.0.0',
    environment: process.env.ENVIRONMENT || 'lab',
  },
  transports: [
    new winston.transports.Console(),
  ],
});

// =============================================================================
// Métricas Prometheus customizadas
// =============================================================================
// O prom-client expõe métricas no formato Prometheus via /metrics
// O Prometheus faz scrape deste endpoint periodicamente

// Registra métricas padrão do Node.js (CPU, memória, event loop, etc.)
client.collectDefaultMetrics({
  labels: { service: 'api-node' },
});

// Contador de requisições HTTP
const httpRequestsTotal = new client.Counter({
  name: 'http_requests_total',
  help: 'Total de requisições HTTP recebidas',
  labelNames: ['method', 'route', 'status_code'],
});

// Histograma de duração das requisições
const httpRequestDuration = new client.Histogram({
  name: 'http_request_duration_seconds',
  help: 'Duração das requisições HTTP em segundos',
  labelNames: ['method', 'route', 'status_code'],
  // Buckets em segundos — ajuste conforme o SLO da sua aplicação
  buckets: [0.001, 0.005, 0.01, 0.05, 0.1, 0.5, 1, 2, 5],
});

// Gauge de conexões ativas com o banco
const dbConnectionsActive = new client.Gauge({
  name: 'db_connections_active',
  help: 'Número de conexões ativas com o PostgreSQL',
});

// Contador de mensagens publicadas no RabbitMQ
const messagesPublished = new client.Counter({
  name: 'messages_published_total',
  help: 'Total de mensagens publicadas no RabbitMQ',
  labelNames: ['queue'],
});

// =============================================================================
// Conexões com serviços externos
// =============================================================================

// PostgreSQL
const pgPool = new Pool({
  host: process.env.POSTGRES_HOST || 'postgresql.middleware.svc.cluster.local',
  port: parseInt(process.env.POSTGRES_PORT || '5432'),
  database: process.env.POSTGRES_DB || 'labdb',
  user: process.env.POSTGRES_USER || 'labuser',
  password: process.env.POSTGRES_PASSWORD || 'labpass123',
  max: 10,                    // Máximo de conexões no pool
  idleTimeoutMillis: 30000,   // Fecha conexões ociosas após 30s
  connectionTimeoutMillis: 5000,
});

// Atualiza gauge de conexões
pgPool.on('connect', () => dbConnectionsActive.inc());
pgPool.on('remove', () => dbConnectionsActive.dec());

// Redis
const redisClient = createClient({
  url: `redis://:${process.env.REDIS_PASSWORD || 'redis123'}@${process.env.REDIS_HOST || 'redis-master.middleware.svc.cluster.local'}:6379`,
});

redisClient.on('error', (err) => logger.error('Redis error', { error: err.message }));
redisClient.on('connect', () => logger.info('Redis conectado'));

// Conectar ao Redis
redisClient.connect().catch((err) => {
  logger.error('Falha ao conectar ao Redis', { error: err.message });
});

// RabbitMQ — conexão lazy (conecta quando necessário)
let rabbitChannel = null;

async function getRabbitChannel() {
  if (rabbitChannel) return rabbitChannel;

  const rabbitUrl = `amqp://${process.env.RABBITMQ_USER || 'admin'}:${process.env.RABBITMQ_PASSWORD || 'admin123'}@${process.env.RABBITMQ_HOST || 'rabbitmq.middleware.svc.cluster.local'}:5672`;

  const connection = await amqp.connect(rabbitUrl);
  rabbitChannel = await connection.createChannel();

  // Declara a fila (cria se não existir)
  await rabbitChannel.assertQueue('tasks', {
    durable: true,  // Fila persiste após restart do RabbitMQ
    arguments: {
      'x-message-ttl': 3600000,  // Mensagens expiram após 1 hora
    },
  });

  logger.info('RabbitMQ conectado');
  return rabbitChannel;
}

// =============================================================================
// Aplicação Express
// =============================================================================
const app = express();
app.use(express.json());

// Middleware de métricas — registra duração e contagem de todas as requisições
app.use((req, res, next) => {
  const start = Date.now();
  const requestId = uuidv4();

  // Adiciona request ID para correlação de logs e traces
  req.requestId = requestId;
  res.setHeader('X-Request-ID', requestId);

  res.on('finish', () => {
    const duration = (Date.now() - start) / 1000;
    const route = req.route?.path || req.path;

    httpRequestsTotal.inc({
      method: req.method,
      route,
      status_code: res.statusCode,
    });

    httpRequestDuration.observe(
      { method: req.method, route, status_code: res.statusCode },
      duration
    );

    // Log estruturado de cada requisição
    logger.info('HTTP request', {
      method: req.method,
      path: req.path,
      status: res.statusCode,
      duration_ms: Math.round(duration * 1000),
      request_id: requestId,
    });
  });

  next();
});

// =============================================================================
// Rotas
// =============================================================================

// Health check — usado pelo Kubernetes para liveness probe
app.get('/health', (req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// Readiness check — verifica se a app está pronta para receber tráfego
// Kubernetes usa isso para decidir se o pod deve receber requisições
app.get('/ready', async (req, res) => {
  const checks = {};

  // Verifica PostgreSQL
  try {
    await pgPool.query('SELECT 1');
    checks.postgres = 'ok';
  } catch (err) {
    checks.postgres = `error: ${err.message}`;
  }

  // Verifica Redis
  try {
    await redisClient.ping();
    checks.redis = 'ok';
  } catch (err) {
    checks.redis = `error: ${err.message}`;
  }

  const allOk = Object.values(checks).every(v => v === 'ok');
  res.status(allOk ? 200 : 503).json({ status: allOk ? 'ready' : 'not ready', checks });
});

// Métricas Prometheus — o Prometheus faz scrape deste endpoint
app.get('/metrics', async (req, res) => {
  res.set('Content-Type', client.register.contentType);
  res.end(await client.register.metrics());
});

// =============================================================================
// API de Pedidos (simula e-commerce)
// =============================================================================

// Listar pedidos (com cache Redis)
app.get('/api/orders', async (req, res) => {
  const requestId = req.requestId;

  try {
    // Tenta buscar do cache Redis primeiro
    const cached = await redisClient.get('orders:list');
    if (cached) {
      logger.info('Cache hit para orders:list', { request_id: requestId });
      return res.json({ source: 'cache', data: JSON.parse(cached) });
    }

    // Cache miss — busca do banco
    logger.info('Cache miss para orders:list, buscando do banco', { request_id: requestId });
    const result = await pgPool.query(
      'SELECT * FROM orders ORDER BY created_at DESC LIMIT 50'
    );

    // Armazena no cache por 30 segundos
    await redisClient.setEx('orders:list', 30, JSON.stringify(result.rows));

    res.json({ source: 'database', data: result.rows });
  } catch (err) {
    logger.error('Erro ao buscar pedidos', { error: err.message, request_id: requestId });
    res.status(500).json({ error: 'Erro interno', request_id: requestId });
  }
});

// Criar pedido e publicar evento no RabbitMQ
app.post('/api/orders', async (req, res) => {
  const requestId = req.requestId;
  const { customer_id, product_id, quantity } = req.body;

  if (!customer_id || !product_id || !quantity) {
    return res.status(400).json({ error: 'customer_id, product_id e quantity são obrigatórios' });
  }

  try {
    // Insere no banco
    const result = await pgPool.query(
      'INSERT INTO orders (customer_id, product_id, quantity, status) VALUES ($1, $2, $3, $4) RETURNING *',
      [customer_id, product_id, quantity, 'pending']
    );

    const order = result.rows[0];

    // Invalida o cache
    await redisClient.del('orders:list');

    // Publica evento no RabbitMQ para processamento assíncrono
    const channel = await getRabbitChannel();
    const message = JSON.stringify({
      event: 'order.created',
      order_id: order.id,
      customer_id: order.customer_id,
      product_id: order.product_id,
      quantity: order.quantity,
      timestamp: new Date().toISOString(),
      request_id: requestId,
    });

    channel.sendToQueue('tasks', Buffer.from(message), {
      persistent: true,  // Mensagem persiste após restart do RabbitMQ
      contentType: 'application/json',
    });

    messagesPublished.inc({ queue: 'tasks' });

    logger.info('Pedido criado e evento publicado', {
      order_id: order.id,
      request_id: requestId,
    });

    res.status(201).json(order);
  } catch (err) {
    logger.error('Erro ao criar pedido', { error: err.message, request_id: requestId });
    res.status(500).json({ error: 'Erro interno', request_id: requestId });
  }
});

// Endpoint para simular carga de CPU (para testar HPA)
app.get('/api/stress/cpu', (req, res) => {
  const duration = parseInt(req.query.duration || '5000');
  const start = Date.now();

  logger.warn('Iniciando stress de CPU', { duration_ms: duration });

  // Simula carga de CPU com cálculo intensivo
  while (Date.now() - start < duration) {
    Math.sqrt(Math.random() * 1000000);
  }

  res.json({ message: `CPU stress por ${duration}ms concluído` });
});

// Endpoint para simular memory leak (para testar OOMKill)
const memoryLeakStore = [];
app.get('/api/stress/memory', (req, res) => {
  const mb = parseInt(req.query.mb || '10');
  logger.warn('Alocando memória', { mb });

  // Aloca ~1MB por iteração
  for (let i = 0; i < mb; i++) {
    memoryLeakStore.push(new Array(1024 * 128).fill('x'));
  }

  res.json({
    message: `${mb}MB alocados`,
    total_allocated_mb: Math.round(memoryLeakStore.length * 0.5),
  });
});

// Endpoint para simular erro (para testar alertas)
app.get('/api/error', (req, res) => {
  const rate = parseFloat(req.query.rate || '0.5');
  if (Math.random() < rate) {
    logger.error('Erro simulado', { rate });
    return res.status(500).json({ error: 'Erro simulado para testes' });
  }
  res.json({ message: 'OK' });
});

// =============================================================================
// Inicialização
// =============================================================================
const PORT = process.env.PORT || 3000;

app.listen(PORT, () => {
  logger.info(`API iniciada na porta ${PORT}`, {
    port: PORT,
    environment: process.env.ENVIRONMENT || 'lab',
    node_version: process.version,
  });
});

// Graceful shutdown
process.on('SIGTERM', async () => {
  logger.info('Recebido SIGTERM, encerrando gracefully...');
  await pgPool.end();
  await redisClient.quit();
  process.exit(0);
});
