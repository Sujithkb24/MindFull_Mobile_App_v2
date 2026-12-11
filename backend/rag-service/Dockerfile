FROM python:3.11-slim
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
RUN python -c "from sentence_transformers import SentenceTransformer as S; S('intfloat/multilingual-e5-small')"
COPY . .
ENV PORT=8001
CMD ["sh","-c","uvicorn app.main:app --host 0.0.0.0 --port ${PORT}"]
