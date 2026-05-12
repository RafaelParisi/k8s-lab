#!/usr/bin/env python3
# =============================================================================
# consumer.py — Consumer Python alternativo (demonstra padrão diferente)
# =============================================================================
# Diferente do worker.py, este consumer usa polling ao invés de push.
# Útil para demonstrar diferentes padrões de consumo de mensagens.
# =============================================================================

import os
import json
import time
import signal
import logging
from prometheus_client import Counter, Gauge, start_http_server

logging.basicConfig(
    level=logging.INFO,
    format='{"time": "%(asctime)s", "level": "%(levelname)s", "service": "consumer-python", "message": "%(message)s"}',
)
logger = logging.getLogger(__name__)

# Métricas
messages_consumed = Counter('consumer_messages_total', 'Total de mensagens consumidas', ['status'])
queue_depth = Gauge('consumer_queue_depth', 'Profundidade atual da fila observada')

start_http_server(8001)

running = True

def handle_shutdown(signum, frame):
    global running
    logger.info("Encerrando consumer...")
    running = False

signal.signal(signal.SIGTERM, handle_shutdown)

def main():
    import pika

    RABBITMQ_HOST = os.getenv('RABBITMQ_HOST', 'rabbitmq.middleware.svc.cluster.local')
    RABBITMQ_USER = os.getenv('RABBITMQ_USER', 'admin')
    RABBITMQ_PASS = os.getenv('RABBITMQ_PASSWORD', 'admin123')
    QUEUE = os.getenv('RABBITMQ_QUEUE', 'tasks')

    credentials = pika.PlainCredentials(RABBITMQ_USER, RABBITMQ_PASS)
    params = pika.ConnectionParameters(host=RABBITMQ_HOST, credentials=credentials)

    while running:
        try:
            connection = pika.BlockingConnection(params)
            channel = connection.channel()
            # Usa passive=True para não redeclarar com argumentos diferentes
            # A fila já existe com x-message-ttl=3600000 (criada pelo producer-go)
            try:
                channel.queue_declare(queue=QUEUE, durable=True, passive=True)
            except Exception:
                channel.queue_declare(
                    queue=QUEUE,
                    durable=True,
                    arguments={'x-message-ttl': 3600000},
                )

            logger.info(f"Consumer conectado. Fila: {QUEUE}")

            while running:
                method, properties, body = channel.basic_get(queue=QUEUE, auto_ack=False)

                if method:
                    try:
                        message = json.loads(body)
                        logger.info(f"Mensagem recebida: {message.get('event', 'unknown')}")
                        time.sleep(0.1)  # Simula processamento
                        channel.basic_ack(delivery_tag=method.delivery_tag)
                        messages_consumed.labels(status='success').inc()
                    except Exception as e:
                        logger.error(f"Erro: {e}")
                        channel.basic_nack(delivery_tag=method.delivery_tag, requeue=False)
                        messages_consumed.labels(status='error').inc()
                else:
                    time.sleep(1)  # Fila vazia, aguarda

            connection.close()

        except Exception as e:
            logger.error(f"Erro de conexão: {e}")
            time.sleep(5)

if __name__ == '__main__':
    main()
