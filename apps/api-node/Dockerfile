# =============================================================================
# Dockerfile — API Node.js
# =============================================================================
# Multi-stage build para imagem menor e mais segura
# =============================================================================

# Stage 1: Instalar dependências
FROM node:20-alpine AS deps

WORKDIR /app

# Copia apenas os arquivos de dependências primeiro
# Isso aproveita o cache do Docker — só reinstala se package.json mudar
COPY package*.json ./
RUN npm ci --omit=dev

# Stage 2: Imagem final
FROM node:20-alpine AS runner

# Cria usuário não-root para segurança
# Nunca rode containers como root em produção!
RUN addgroup -g 1001 -S nodejs && \
    adduser -S nodejs -u 1001

WORKDIR /app

# Copia dependências do stage anterior
COPY --from=deps --chown=nodejs:nodejs /app/node_modules ./node_modules

# Copia código-fonte
COPY --chown=nodejs:nodejs src/ ./src/
COPY --chown=nodejs:nodejs package.json ./

# Muda para usuário não-root
USER nodejs

# Porta da aplicação
EXPOSE 3000

# Health check do Docker (diferente do K8s probe)
HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
  CMD wget -qO- http://localhost:3000/health || exit 1

# Comando de inicialização
CMD ["node", "src/index.js"]
