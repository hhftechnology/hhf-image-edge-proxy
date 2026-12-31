FROM traefik@sha256:1b619d8d1a5b81c0669c88bb131d09e8fbf578f5105e6d4bc516121ef7db0a09 AS upstream
FROM scratch
COPY --from=upstream /usr/local/bin/traefik /traefik
COPY --from=upstream /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY hhf-local.yaml /etc/traefik/hhf-local.yaml
COPY dynamic/local.yaml /etc/traefik/dynamic/local.yaml
COPY LICENSES/ /usr/share/licenses/hhf-upstream/
USER 10001:10001
EXPOSE 8080/tcp
ENTRYPOINT ["/traefik"]
CMD ["--configFile=/etc/traefik/hhf-local.yaml"]
LABEL org.opencontainers.image.vendor="HHF Technology" org.opencontainers.image.title="HHF Edge Proxy"
