FROM rclone/rclone:1.76.0

LABEL org.opencontainers.image.title="davbridge" \
      org.opencontainers.image.description="Expose an FTP/SFTP storage upstream as a standard WebDAV endpoint" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.source="https://github.com/yourname/davbridge"

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

ENV XDG_CONFIG_HOME=/tmp/rclone \
    PORT=8080 \
    VFS_CACHE_DIR=/cache

RUN mkdir -p /cache

EXPOSE 8080

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
