#!/bin/bash
root=$(pwd)

# Start Docker
if docker info >/dev/null 2>&1; then
    echo "✅ Docker running..."
else
    echo "❌ Docker is not running. Attempting to start Docker Desktop..."
    open -a Docker
    while ! docker info >/dev/null 2>&1; do
        echo "⏳ Waiting for Docker to start..."
        sleep 2
    done
    echo "✅ Docker running..."
fi

# Docker build for lambda layer: Dockerfile creates /var/task/python, copy /var/task/python to /build or current folder
echo "✅ Docker starting for Lambda layer..."
cd "$root/lambda_layer"
docker build --platform linux/amd64 -t lambda_layer .
docker run --rm -v "$(pwd)":/build --entrypoint "" lambda_layer sh -c "cp -r /var/task/python /build/"

# Docker build for lambda layer: Dockerfile creates /var/task, copy /var/task/python to /build or current folder
echo "✅ Docker starting for Lambda function..."
cd "$root/businesses_lambda"
docker build --platform linux/amd64 -t businesses_lambda .
docker run --rm -v "$(pwd)":/build --entrypoint "" businesses_lambda sh -c "cp -r /var/task/* /build/"

# Docker build for lambda layer: Dockerfile creates /var/task, copy /var/task/python to /build or current folder
echo "✅ Docker starting for Lambda function..."
cd "$root/businesses_api_lambda"
docker build --platform linux/amd64 -t businesses_api_lambda .
docker run --rm -v "$(pwd)":/build --entrypoint "" businesses_api_lambda sh -c "cp -r /var/task/* /build/"

# Deploy Terraform
echo "✅ Terraform deploying..."
cd "$root/terraform"
# terraform init -upgrade
# terraform destroy -auto-approve
terraform init
terraform plan
terraform apply -auto-approve
