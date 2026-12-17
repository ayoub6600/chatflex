# «نانو ليبو» server image for any GPU host. Build: docker build -t nano-libo tools/nano_libo
FROM pytorch/pytorch:2.9.1-cuda12.8-cudnn9-runtime
RUN pip install --no-cache-dir "diffusers>=0.36" transformers accelerate peft sentencepiece pillow spandrel "fastapi[standard]"
WORKDIR /app
COPY server.py .
ENV HF_HOME=/models
EXPOSE 8000
CMD ["uvicorn", "server:app", "--host", "0.0.0.0", "--port", "8000"]
