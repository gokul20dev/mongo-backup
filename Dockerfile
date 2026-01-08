FROM node:18-slim

WORKDIR /app

RUN apt-get update && \
    apt-get install -y \
      curl \
      gnupg \
      ca-certificates \
      lsb-release \
      cron \
      unzip \
      zip \
      bash && \
    mkdir -p /etc/apt/keyrings && \
    curl -fsSL https://pgp.mongodb.com/server-7.0.asc | gpg --dearmor -o /etc/apt/keyrings/mongodb.gpg && \
    echo "deb [signed-by=/etc/apt/keyrings/mongodb.gpg arch=amd64] https://repo.mongodb.org/apt/debian bookworm/mongodb-org/7.0 main" \
      | tee /etc/apt/sources.list.d/mongodb-org-7.0.list && \
    apt-get update && \
    apt-get install -y \
      mongodb-database-tools \
      mongodb-mongosh && \
    rm -rf /var/lib/apt/lists/*

# copy backend only
COPY backend/ /app/

# copy scripts folder
COPY Scripts/ /app/Scripts/

# permissions
RUN chmod +x /app/Scripts/*.sh

# install node dependencies
RUN npm install

RUN touch /var/log/cron.log

CMD ["bash", "-c", "service cron start && node server.js"]
