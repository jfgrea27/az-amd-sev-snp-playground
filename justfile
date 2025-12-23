tf-backend-init:
    ./init-tfstate.sh

tf-cpu:
    terraform apply -var="subscription_id=${TF_SUBSCRIPTION_ID}" -var="enclave_type=cpu"

tf-gpu:
    terraform apply -var="subscription_id=${TF_SUBSCRIPTION_ID}" -var="enclave_type=gpu"

connect-enclave:
    terraform output -raw ssh_private_key > vm_key.pem && \
    chmod 600  vm_key.pem && \
    ssh-keygen -R $(terraform output -raw public_ip) && \
    ssh -i vm_key.pem $(terraform output -raw admin_username)@$(terraform output -raw public_ip)