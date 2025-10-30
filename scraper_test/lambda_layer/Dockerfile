FROM --platform=linux/amd64 amazon/aws-lambda-python:3.9
WORKDIR /var/task
COPY requirements.txt .
RUN pip install -r requirements.txt --target ./python