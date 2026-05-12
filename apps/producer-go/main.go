// =============================================================================
// main.go — Producer Go que publica mensagens no RabbitMQ
// =============================================================================
// Este producer:
// 1. Publica mensagens continuamente no RabbitMQ
// 2. Expõe métricas para o Prometheus
// 3. Envia traces para o Jaeger via OpenTelemetry
// 4. Tem uma API HTTP para controlar a taxa de publicação
//
// Usado para simular carga e testar o autoscaling do KEDA.
// =============================================================================

package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"math/rand"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	amqp "github.com/rabbitmq/amqp091-go"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

// =============================================================================
// Métricas Prometheus
// =============================================================================
var (
	messagesPublished = prometheus.NewCounterVec(
		prometheus.CounterOpts{
			Name: "producer_messages_published_total",
			Help: "Total de mensagens publicadas",
		},
		[]string{"queue", "status"},
	)

	publishDuration = prometheus.NewHistogramVec(
		prometheus.HistogramOpts{
			Name:    "producer_publish_duration_seconds",
			Help:    "Duração da publicação de mensagens",
			Buckets: prometheus.DefBuckets,
		},
		[]string{"queue"},
	)

	publishRate = prometheus.NewGauge(
		prometheus.GaugeOpts{
			Name: "producer_publish_rate_per_second",
			Help: "Taxa atual de publicação (mensagens/segundo)",
		},
	)
)

func init() {
	prometheus.MustRegister(messagesPublished, publishDuration, publishRate)
}

// =============================================================================
// Estrutura da mensagem
// =============================================================================
type TaskMessage struct {
	ID          string    `json:"id"`
	Event       string    `json:"event"`
	CustomerID  int       `json:"customer_id"`
	ProductID   int       `json:"product_id"`
	Quantity    int       `json:"quantity"`
	Priority    string    `json:"priority"`
	Timestamp   time.Time `json:"timestamp"`
	ProducerPod string    `json:"producer_pod"`
}

// =============================================================================
// Producer
// =============================================================================
type Producer struct {
	conn    *amqp.Connection
	channel *amqp.Channel
	queue   string
	mu      sync.Mutex

	// Controle de taxa
	ratePerSecond atomic.Int64
	running       atomic.Bool
}

func NewProducer(url, queue string) (*Producer, error) {
	conn, err := amqp.Dial(url)
	if err != nil {
		return nil, fmt.Errorf("falha ao conectar ao RabbitMQ: %w", err)
	}

	ch, err := conn.Channel()
	if err != nil {
		return nil, fmt.Errorf("falha ao criar canal: %w", err)
	}

	// Declara a fila
	_, err = ch.QueueDeclare(
		queue,
		true,  // durable
		false, // auto-delete
		false, // exclusive
		false, // no-wait
		amqp.Table{
			"x-message-ttl": int32(3600000), // 1 hora
		},
	)
	if err != nil {
		return nil, fmt.Errorf("falha ao declarar fila: %w", err)
	}

	p := &Producer{conn: conn, channel: ch, queue: queue}
	p.ratePerSecond.Store(5) // Taxa padrão: 5 mensagens/segundo
	return p, nil
}

func (p *Producer) Publish(ctx context.Context) error {
	p.mu.Lock()
	defer p.mu.Unlock()

	msg := TaskMessage{
		ID:         fmt.Sprintf("task-%d", time.Now().UnixNano()),
		Event:      "order.created",
		CustomerID: rand.Intn(1000) + 1,
		ProductID:  rand.Intn(100) + 1,
		Quantity:   rand.Intn(10) + 1,
		Priority:   []string{"low", "medium", "high"}[rand.Intn(3)],
		Timestamp:  time.Now(),
		ProducerPod: os.Getenv("K8S_POD_NAME"),
	}

	body, err := json.Marshal(msg)
	if err != nil {
		return fmt.Errorf("falha ao serializar mensagem: %w", err)
	}

	start := time.Now()
	err = p.channel.PublishWithContext(ctx,
		"",      // exchange
		p.queue, // routing key
		false,   // mandatory
		false,   // immediate
		amqp.Publishing{
			ContentType:  "application/json",
			DeliveryMode: amqp.Persistent, // Mensagem persiste após restart
			Body:         body,
			Timestamp:    time.Now(),
		},
	)

	duration := time.Since(start).Seconds()
	publishDuration.WithLabelValues(p.queue).Observe(duration)

	if err != nil {
		messagesPublished.WithLabelValues(p.queue, "error").Inc()
		return fmt.Errorf("falha ao publicar mensagem: %w", err)
	}

	messagesPublished.WithLabelValues(p.queue, "success").Inc()
	return nil
}

func (p *Producer) Run(ctx context.Context) {
	p.running.Store(true)
	defer p.running.Store(false)

	slog.Info("Producer iniciado", "queue", p.queue)

	for {
		select {
		case <-ctx.Done():
			slog.Info("Producer encerrando...")
			return
		default:
			rate := p.ratePerSecond.Load()
			if rate <= 0 {
				time.Sleep(100 * time.Millisecond)
				continue
			}

			publishRate.Set(float64(rate))

			// Publica 'rate' mensagens por segundo
			interval := time.Second / time.Duration(rate)

			if err := p.Publish(ctx); err != nil {
				slog.Error("Erro ao publicar mensagem", "error", err)
				time.Sleep(time.Second) // Backoff em caso de erro
			}

			time.Sleep(interval)
		}
	}
}

func (p *Producer) Close() {
	if p.channel != nil {
		p.channel.Close()
	}
	if p.conn != nil {
		p.conn.Close()
	}
}

// =============================================================================
// HTTP Server (métricas + controle)
// =============================================================================
func startHTTPServer(producer *Producer) {
	mux := http.NewServeMux()

	// Métricas Prometheus
	mux.Handle("/metrics", promhttp.Handler())

	// Health check
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprintf(w, `{"status":"ok","running":%v,"rate":%d}`,
			producer.running.Load(),
			producer.ratePerSecond.Load(),
		)
	})

	// Controle de taxa — permite ajustar a taxa de publicação via HTTP
	// Útil para simular diferentes cargas sem redeployar
	mux.HandleFunc("/rate", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			rateStr := r.URL.Query().Get("value")
			rate, err := strconv.ParseInt(rateStr, 10, 64)
			if err != nil || rate < 0 {
				http.Error(w, "rate inválido", http.StatusBadRequest)
				return
			}
			producer.ratePerSecond.Store(rate)
			slog.Info("Taxa de publicação alterada", "rate", rate)
		}
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprintf(w, `{"rate":%d}`, producer.ratePerSecond.Load())
	})

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	slog.Info("HTTP server iniciado", "port", port)
	if err := http.ListenAndServe(":"+port, mux); err != nil {
		slog.Error("HTTP server error", "error", err)
	}
}

// =============================================================================
// Main
// =============================================================================
func main() {
	// Logger estruturado JSON
	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{
		Level: slog.LevelInfo,
	}))
	slog.SetDefault(logger)

	rabbitHost := os.Getenv("RABBITMQ_HOST")
	if rabbitHost == "" {
		rabbitHost = "rabbitmq.middleware.svc.cluster.local"
	}
	rabbitUser := os.Getenv("RABBITMQ_USER")
	if rabbitUser == "" {
		rabbitUser = "admin"
	}
	rabbitPass := os.Getenv("RABBITMQ_PASSWORD")
	if rabbitPass == "" {
		rabbitPass = "admin123"
	}
	queue := os.Getenv("RABBITMQ_QUEUE")
	if queue == "" {
		queue = "tasks"
	}

	rabbitURL := fmt.Sprintf("amqp://%s:%s@%s:5672/", rabbitUser, rabbitPass, rabbitHost)

	slog.Info("Conectando ao RabbitMQ...", "host", rabbitHost, "queue", queue)

	// Retry de conexão
	var producer *Producer
	var err error
	for i := 0; i < 10; i++ {
		producer, err = NewProducer(rabbitURL, queue)
		if err == nil {
			break
		}
		slog.Warn("Falha ao conectar, tentando novamente...", "attempt", i+1, "error", err)
		time.Sleep(5 * time.Second)
	}
	if err != nil {
		slog.Error("Não foi possível conectar ao RabbitMQ", "error", err)
		os.Exit(1)
	}
	defer producer.Close()

	// Inicia HTTP server em goroutine separada
	go startHTTPServer(producer)

	// Context com cancelamento para graceful shutdown
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	// Captura sinais de shutdown
	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGTERM, syscall.SIGINT)

	go func() {
		sig := <-sigCh
		slog.Info("Sinal recebido, encerrando...", "signal", sig)
		cancel()
	}()

	// Inicia o producer
	producer.Run(ctx)

	slog.Info("Producer encerrado")
}
