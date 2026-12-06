FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY collector.py .
# 루트가 아닌 사용자로 실행 (⑤ 최소 권한)
RUN useradd -r -u 10001 collector
USER collector
EXPOSE 8080
CMD ["python", "-u", "collector.py"]
