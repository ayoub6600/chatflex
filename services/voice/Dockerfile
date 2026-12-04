# CPU image for a plain server. It works, but on CPU a reply takes about four
# times its own length to generate; a GPU (see modal_app.py) is near real time.
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg libsndfile1 \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --extra-index-url https://download.pytorch.org/whl/cpu \
        torch==2.6.0+cpu torchaudio==2.6.0+cpu \
    && pip install --no-cache-dir -r requirements.txt
COPY voice_service.py .
COPY voices voices
# On a shared server, step aside when the other apps need more than half the
# CPU, and keep at most 3 replies waiting; the API then tries another server.
ENV VOICE_PRELOAD=1 HF_HOME=/cache VOICE_MAX_OTHERS_SHARE=0.5 VOICE_MAX_WAITING=3
VOLUME /cache
EXPOSE 8077
CMD ["uvicorn", "voice_service:app", "--host", "0.0.0.0", "--port", "8077"]
