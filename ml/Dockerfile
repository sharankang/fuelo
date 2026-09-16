# Fuelo classifier service. Serves the trained MobileNetV2 when weights are
# mounted, and the deterministic stub when they are not.
FROM python:3.12-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends curl \
 && rm -rf /var/lib/apt/lists/*

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /srv/ml

COPY ml/requirements.txt /srv/ml/requirements.txt
RUN pip install --no-cache-dir -r /srv/ml/requirements.txt

# Only the service and its label contract. Weights are deliberately NOT baked
# in: they are git-ignored, they would bloat the image, and mounting them keeps
# the stub fallback honest. See docker-compose.yml.
COPY ml/service.py /srv/ml/service.py
COPY ml/labels.json /srv/ml/labels.json

EXPOSE 8001
CMD ["uvicorn", "service:app", "--host", "0.0.0.0", "--port", "8001"]
