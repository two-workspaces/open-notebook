# Open Notebook from its official image (python:3.12-slim with the FastAPI API, the
# background worker and the built Next.js frontend under supervisord). SurrealDB runs as its
# own service. Bump the tag to upgrade: the API migrates the database when it starts.
FROM lfnovo/open_notebook:1.16.0

# Railway wrapper: checks, notice page, supervisord stop-on-FATAL, worker restart after
# SurrealDB restarts (see railway/entrypoint.sh and railway/dbwatch.py).
COPY railway/ /usr/local/share/railway/
RUN chmod 0755 /usr/local/share/railway/entrypoint.sh \
 && sh -n /usr/local/share/railway/entrypoint.sh \
 && /usr/local/bin/python3 -m py_compile /usr/local/share/railway/notice.py \
      /usr/local/share/railway/check.py /usr/local/share/railway/fatal-listener.py \
      /usr/local/share/railway/dbwatch.py \
 && grep -q '^\[program:api\]' /etc/supervisor/conf.d/supervisord.conf \
 && cat /usr/local/share/railway/supervisord-railway.conf >> /etc/supervisor/conf.d/supervisord.conf \
 && sed -i -e 's|^command=uv run --no-sync uvicorn |command=/app/.venv/bin/uvicorn |' \
           -e 's|"uv run --no-sync surreal-commands-worker |"/app/.venv/bin/surreal-commands-worker |' \
        /etc/supervisor/conf.d/supervisord.conf \
 && grep -q '^command=/app/.venv/bin/uvicorn ' /etc/supervisor/conf.d/supervisord.conf \
 && grep -q '"/app/.venv/bin/surreal-commands-worker ' /etc/supervisor/conf.d/supervisord.conf

# Upstream starts the API and the worker through `uv run`, which stays in memory as a parent
# process (~30 MB each). The build above starts the venv's programs directly instead, with
# the venv first on PATH as `uv run` would have it. The grep fails the build if upstream
# changes those lines.
ENV PATH=/app/.venv/bin:$PATH

# The browser calls the API through the frontend's own /api/* forwarding on the same
# address (only port 8502 has a public domain), so it works on the Railway domain and on a
# custom domain alike. The API listens on localhost only: nothing reaches it except through
# that forwarding. Logs at INFO instead of upstream's DEBUG. glibc malloc: two arenas, and
# blocks over 128 KB (a PDF's bytes and text while a source is processed) go back to the
# system when freed instead of staying in the worker. A variable overrides any of these.
ENV API_URL=/api \
    API_HOST=127.0.0.1 \
    INTERNAL_API_URL=http://127.0.0.1:5055 \
    LOGURU_LEVEL=INFO \
    MALLOC_ARENA_MAX=2 \
    MALLOC_MMAP_THRESHOLD_=131072 \
    MALLOC_TRIM_THRESHOLD_=131072

# ENTRYPOINT clears the image's CMD; the start script runs upstream's entrypoint and
# supervisord itself.
ENTRYPOINT ["/usr/local/share/railway/entrypoint.sh"]
CMD []
