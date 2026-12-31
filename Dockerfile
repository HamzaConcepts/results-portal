FROM python:3.13-slim

WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app ./app

ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION \
    STATE_FILE=/data/portal-state.json
EXPOSE 8000

RUN useradd --create-home appuser && mkdir /data && chown appuser /data
USER appuser

CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "1", "--threads", "4", "--access-logfile", "-", "app:create_app()"]
