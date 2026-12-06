FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY simulator.py .
RUN useradd -r -u 10002 sim
USER sim
ENTRYPOINT ["python", "-u", "simulator.py"]
