FROM node:24-alpine
WORKDIR /app
COPY server.js .
ARG COMMIT_SHA=local
ENV COMMIT_SHA=$COMMIT_SHA
USER 1000
EXPOSE 8080
CMD ["node", "server.js"]