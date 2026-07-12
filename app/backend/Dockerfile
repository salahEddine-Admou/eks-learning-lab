# Small, production-ish Node image.
FROM node:20-alpine

WORKDIR /app

# Install deps first so Docker can cache this layer when only code changes.
COPY package.json ./
RUN npm install --omit=dev

COPY . .

# Run as the built-in non-root "node" user.
USER node

EXPOSE 3000
CMD ["node", "server.js"]
