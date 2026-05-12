#!/usr/bin/env python3
# =============================================================================
# worker.py — Worker Python que consome mensagens do RabbitMQ
# =============================================================================
# Este worker:
# 1. Conecta ao RabbitMQ
# 2. Consome mensagens da fila 'tasks'
# 3. Processa cada mensagem (simula trabalho)
# 4. Atualiza o status no PostgreSQL
# 5. Expõe métricas para o Prometheus
# 6. Envia traces para o Jaeger via OpenTelemetry
#
# O KEDA monitora o tamanho da fila e escala este worker automaticamente.
# =============================================================================

import os
import json
import time
import signal
import logging
import threading
from datetime import datetime

import pika
import psycopg2
import psycopg2.pool
from prometheus_client import Counter, Histogram, Gauge, start_http_server
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
from opentelemetry.sdk.resources import Resource
from opentelemetry.semconv.resource import ResourceAttributes

# =============================================================================
# Configuração de Logging estruturado
# =============================================================================
logging.basicConfig(
    level=os.getenv('LOG_LEVEL', 'INFO').upper(),
    format='{"time": "%(asctime)s", "level": "%(levelname)s", "service": "worker-python", '
           '"message": "%(message)s", "module": "%(module)s"}',
    datefmt='%Y-%m-%dT%H:%M:%S'
)
logger = logging.getLogger(__name__)

# =============================================================================
# Configuração do OpenTelemetry
# =============================================================================
OTEL_ENDPOINT = os.getenv(
    'OTEL_EXPORTER_OTLP_ENDPOINT',
    'http://otel-collector.monitoring.svc.cluster.local:4318'
)

resource = Resource.create({
    ResourceAttributes.SERVICE_NAME: os.getenv('SERVICE_NAME', 'worker-python'),
    ResourceAttributes.SERVICE_VERSION: '1.0.0',
    ResourceAttributes.DEPLOYMENT_ENVIRONMENT: os.getenv('ENVIRONMENT', 'lab'),
    'k8s.namespace': os.getenv('K8S_NAMESPACE', 'apps'),
    'k8s.pod.name': os.getenv('K8S_POD_NAME', 'unknown'),
})

provider = TracerProvider(resource=resource)
exporter = OTLPSpanExporter(endpoint=f"{OTEL_ENDPOINT}/v1/traces")
provider.add_span_processor(BatchSpanProcessor(exporter))
trace.set_tracer_provider(provider)
tracer = trace.get_tracer(__name__)

# =============================================================================
# Métricas Prometheus
# =============================================================================
# Inicia servidor de métricas na porta 8000
start_http_server(8000)

messages_processed = Counter(
    'worker_messages_processed_total',
    'Total de mensagens processadas',
    ['queue', 'status']
)

processing_duration = Histogram(
    'worker_message_processing_duration_seconds',
    'Duração do processamento de mensagens',
    ['queue'],
    buckets=[0.01, 0.05, 0.1, 0.5, 1.0, 2.0, 5.0, 10.0]
)

queue_messages_gauge = Gauge(
    'worker_queue_messages_in_flight',
    'Mensagens sendo processadas atualmente'
)

worker_errors = Counter(
    'worker_errors_total',
    'Total de erros no worker',
    ['error_type']
)

# =============================================================================
# Configurações de conexão
# =============================================================================
RABBITMQ_HOST = os.getenv('RABBITMQ_HOST', 'rabbitmq.middleware.svc.cluster.local')
RABBITMQ_USER = os.getenv('RABBITMQ_USER', 'admin')
RABBITMQ_PASS = os.getenv('RABBITMQ_PASSWORD', 'admin123')
RABBITMQ_QUEUE = os.getenv('RABBITMQ_QUEUE', 'tasks')

POSTGRES_HOST = os.getenv('POSTGRES_HOST', 'postgresql.middleware.svc.cluster.local')
POSTGRES_DB   = os.getenv('POSTGRES_DB', 'labdb')
POSTGRES_USER = os.getenv('POSTGRES_USER', 'labuser')
POSTGRES_PASS = os.getenv('POSTGRES_PASSWORD', 'labpass123')

# Pool de conexões PostgreSQL
pg_pool = psycopg2.pool.ThreadedConnectionPool(
    minconn=1,
    maxconn=5,
    host=POSTGRES_HOST,
    database=POSTGRES_DB,
    user=POSTGRES_USER,
    password=POSTGRES_PASS,
    connect_timeout=5,
)

# =============================================================================
# Processamento de mensagens
# =============================================================================
def process_message(body: bytes) -> bool:
    """
    Processa uma mensagem da fila.
    Retorna True se processou com sucesso, False caso contrário.
    """
    with tracer.start_as_current_span("process_message") as span:
        try:
            # Parse da mensagem JSON
            message = json.loads(body.decode('utf-8'))
            order_id = message.get('order_id')
            event_type = message.get('event', 'unknown')

            span.set_attribute("message.event_type", event_type)
            span.set_attribute("message.order_id", str(order_id))

            logger.info(f"Processando mensagem: event={event_type}, order_id={order_id}")

            # Simula trabalho de processamento
            # Em produção, aqui seria a lógica real (enviar email, calcular frete, etc.)
            processing_time = float(os.getenv('PROCESSING_TIME_SECONDS', '0.5'))
            time.sleep(processing_time)

            # Atualiza status no banco de dados
            if order_id:
                with tracer.start_as_current_span("update_database") as db_span:
                    conn = pg_pool.getconn()
                    try:
                        with conn.cursor() as cur:
                            cur.execute(
                                "UPDATE orders SET status = %s, updated_at = %s WHERE id = %s",
                                ('processing', datetime.now(), order_id)
                            )
                            conn.commit()
                            db_span.set_attribute("db.rows_affected", cur.rowcount)
                    finally:
                        pg_pool.putconn(conn)

            logger.info(f"Mensagem processada com sucesso: order_id={order_id}")
            return True

        except json.JSONDecodeError as e:
            logger.error(f"Erro ao parsear mensagem JSON: {e}")
            span.record_exception(e)
            worker_errors.labels(error_type='json_parse').inc()
            return False

        except psycopg2.Error as e:
            logger.error(f"Erro no banco de dados: {e}")
            span.record_exception(e)
            worker_errors.labels(error_type='database').inc()
            return False

        except Exception as e:
            logger.error(f"Erro inesperado: {e}")
            span.record_exception(e)
            worker_errors.labels(error_type='unexpected').inc()
            return False


def on_message(channel, method, properties, body):
    """Callback chamado quando uma mensagem é recebida."""
    queue_messages_gauge.inc()
    start_time = time.time()

    try:
        success = process_message(body)

        duration = time.time() - start_time
        processing_duration.labels(queue=RABBITMQ_QUEUE).observe(duration)

        if success:
            # ACK — confirma que a mensagem foi processada
            channel.basic_ack(delivery_tag=method.delivery_tag)
            messages_processed.labels(queue=RABBITMQ_QUEUE, status='success').inc()
        else:
            # NACK — rejeita a mensagem e a coloca de volta na fila
            # requeue=False envia para a dead letter queue se configurada
            channel.basic_nack(delivery_tag=method.delivery_tag, requeue=False)
            messages_processed.labels(queue=RABBITMQ_QUEUE, status='failed').inc()

    finally:
        queue_messages_gauge.dec()


# =============================================================================
# Conexão com RabbitMQ com retry
# =============================================================================
def connect_rabbitmq(max_retries=10, retry_delay=5):
    """Conecta ao RabbitMQ com retry automático."""
    for attempt in range(max_retries):
        try:
            credentials = pika.PlainCredentials(RABBITMQ_USER, RABBITMQ_PASS)
            parameters = pika.ConnectionParameters(
                host=RABBITMQ_HOST,
                port=5672,
                credentials=credentials,
                heartbeat=600,
                blocked_connection_timeout=300,
            )
            connection = pika.BlockingConnection(parameters)
            channel = connection.channel()

            # Declara a fila com passive=True — apenas verifica se existe,
            # sem tentar recriar com argumentos diferentes.
            # A fila já foi criada pelo producer-go com x-message-ttl=3600000.
            # Redeclará-la com argumentos diferentes causa PRECONDITION_FAILED.
            try:
                channel.queue_declare(queue=RABBITMQ_QUEUE, durable=True, passive=True)
            except Exception:
                # Fila não existe ainda — cria com os mesmos argumentos do producer
                channel.queue_declare(
                    queue=RABBITMQ_QUEUE,
                    durable=True,
                    arguments={'x-message-ttl': 3600000},
                )

            # Prefetch count = 1: processa uma mensagem por vez
            # Isso garante distribuição justa entre múltiplos workers
            channel.basic_qos(prefetch_count=1)

            # Registra o callback de processamento
            channel.basic_consume(
                queue=RABBITMQ_QUEUE,
                on_message_callback=on_message,
            )

            logger.info(f"Conectado ao RabbitMQ: {RABBITMQ_HOST}, fila: {RABBITMQ_QUEUE}")
            return connection, channel

        except Exception as e:
            logger.warning(f"Tentativa {attempt + 1}/{max_retries} falhou: {e}")
            if attempt < max_retries - 1:
                time.sleep(retry_delay)
            else:
                raise


# =============================================================================
# Graceful shutdown
# =============================================================================
shutdown_event = threading.Event()

def handle_shutdown(signum, frame):
    logger.info("Recebido sinal de shutdown, encerrando gracefully...")
    shutdown_event.set()

signal.signal(signal.SIGTERM, handle_shutdown)
signal.signal(signal.SIGINT, handle_shutdown)


# =============================================================================
# Main
# =============================================================================
def main():
    logger.info("Worker Python iniciando...")
    logger.info(f"RabbitMQ: {RABBITMQ_HOST}, Fila: {RABBITMQ_QUEUE}")
    logger.info(f"PostgreSQL: {POSTGRES_HOST}/{POSTGRES_DB}")
    logger.info(f"OTel Endpoint: {OTEL_ENDPOINT}")
    logger.info("Métricas disponíveis em :8000/metrics")

    connection, channel = connect_rabbitmq()

    logger.info("Aguardando mensagens... (Ctrl+C para parar)")

    try:
        # Processa mensagens até receber sinal de shutdown
        while not shutdown_event.is_set():
            connection.process_data_events(time_limit=1)
    except Exception as e:
        logger.error(f"Erro no loop principal: {e}")
    finally:
        logger.info("Fechando conexão com RabbitMQ...")
        if connection and not connection.is_closed:
            connection.close()
        pg_pool.closeall()
        logger.info("Worker encerrado")


if __name__ == '__main__':
    main()
