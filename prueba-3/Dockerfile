FROM nginxinc/nginx-unprivileged:1.30-alpine

ARG APP_VERSION=dev

COPY index.html /usr/share/nginx/html/index.html

USER root
RUN echo version-fija > /usr/share/nginx/html/version.txt
USER 101

EXPOSE 8080
