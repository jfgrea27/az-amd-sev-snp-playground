#!/bin/bash

set -e

echo "Checking if the resource group exists"
az group show --name tfstate-rg
if [ $? -ne 0 ]; then
    echo "Creating the resource group"
    az group create -n tfstate-rg -l $AZ_ENCLAVE_REGION
else
    echo "Resource group tfstate-rg already exists"
fi

echo "Checking if the storage account exists"
az storage account show --name tfstateaccountname --resource-group tfstate-rg
if [ $? -ne 0 ]; then
    echo "Creating the storage account"
    az storage account create \
        -n tfstateaccountname \
        -g tfstate-rg \
        -l $AZ_ENCLAVE_REGION \
        --sku Standard_LRS
else
    echo "Storage account tfstateaccountname already exists"
fi

ACCOUNT_KEY=$(az storage account keys list \
    -g tfstate-rg \
    -n tfstateaccountname \
    --query '[0].value' -o tsv)

echo "Checking if the container exists"
az storage container show --name tfstate --account-name tfstateaccountname --account-key $ACCOUNT_KEY
if [ $? -ne 0 ]; then
    echo "Creating the container"
    az storage container create \
        -n tfstate \
        --account-name tfstateaccountname \
        --account-key $ACCOUNT_KEY
else
    echo "Container tfstate already exists"
fi
