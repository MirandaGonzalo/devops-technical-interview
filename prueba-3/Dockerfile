FROM nginxinc/nginx-unprivileged:latest

ARG APP_VERSION=dev

COPY index.html /usr/share/nginx/html/index.html

USER root
RUN printf '%s\n' "${APP_VERSION}" > /usr/share/nginx/html/version.txt
USER 101

EXPOSE 8080
