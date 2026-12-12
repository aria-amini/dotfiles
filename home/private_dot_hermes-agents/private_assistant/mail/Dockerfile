# Read-only Gmail gateway for the Hermes assistant (see gateway.py), with a
# prompt-injection classifier (guard.py) that runs on the CPU.

# Fetch the classifier at a fixed revision and check the weights' checksum.
FROM python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7 AS model
ARG REPO=https://huggingface.co/protectai/deberta-v3-base-prompt-injection-v2/resolve/90c9989b1a342275dd0d1a95aad283c04e075671/onnx
ADD --checksum=sha256:f0ea7f239f765aedbde7c9e163a7cb38a79c5b8853d3f76db5152172047b228c ${REPO}/model.onnx /models/prompt-injection/model.onnx
ADD ${REPO}/tokenizer.json /models/prompt-injection/tokenizer.json
RUN chmod -R a+rX /models

FROM python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7
RUN pip install --no-cache-dir onnxruntime==1.32.0 tokenizers==0.23.3 numpy==2.5.5
COPY --from=model /models /models
COPY gateway.py guard.py /app/
WORKDIR /app
USER 1000:1000
CMD ["python", "-u", "/app/gateway.py"]
