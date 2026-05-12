FROM python:3.11-slim

RUN useradd -m -u 1001 consumer

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY --chown=consumer:consumer consumer.py .

USER consumer

EXPOSE 8001

HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8001/metrics')" || exit 1

CMD ["python", "consumer.py"]
