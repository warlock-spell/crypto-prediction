# Local Development Environment Setup

This directory contains scripts and configurations for spinning up a local Kubernetes cluster using `kind` (Kubernetes IN Docker).

## 1. Environment Setup (`direnv`)

We use `direnv` to automatically load environment variables when you enter this directory. This prevents Kubernetes configurations for this project from cluttering your global `~/.kube/config`.

### Installation & Hook Setup
1. Ensure `direnv` is installed (`brew install direnv` on macOS).
2. Hook `direnv` into your shell (for `zsh`):
   ```bash
   echo 'eval "$(direnv hook zsh)"' >> ~/.zshrc
   source ~/.zshrc
   ```

### Configuring Local Variables
1. Copy the sample environment file:
   ```bash
   cp .env.sample .env.local
   ```
2. Modify `.env.local` to point to your desired local path.
3. Allow `direnv` to load the variables in this folder:
   ```bash
   direnv allow
   ```
*If successful, you'll see a message like `direnv: export +KUBECONFIG`.*

## 2. Creating the Cluster

Once your environment variables are loaded, you can run the cluster creation script. Because `$KUBECONFIG` is set via `.env.local`, the new cluster's config will be isolated in the file you specified.

1. Navigate to the kind directory:
   ```bash
   cd kind
   ```
2. Make sure the script is executable (if not already):
   ```bash
   chmod +x create_cluster.sh
   ```
3. Run the script:
   ```bash
   ./create_cluster.sh
   ```

## 3. Monitor Kubernetes

**Important:** Because your `KUBECONFIG` is isolated via `direnv`, tools like `kubectl` and `k9s` will only connect to your local cluster if they are executed from inside this `deployments/dev` directory! 

1. Ensure you are in the correct directory:
   ```bash
   cd deployments/dev
   ```
2. Run the command `k9s --all-namespaces` to check all the namespaces.
   *(Alternatively, from anywhere: `k9s --kubeconfig ~/.kube/config-crypto-prediction-service-dev`)*
3. Inside `k9s`, press `:` and type `svc` to check all services.
4. To check Kubernetes exposed tcp ports, use this command: `nc -vvv localhost 31234`.
