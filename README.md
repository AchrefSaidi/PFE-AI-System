# Root Capital - Dbi-Agents

## Development Environment Setup

Welcome to the DBI AGENTS project! This guide will help you quickly set up your local development environment so you can start contributing within 30 minutes.

## Prerequisites

Ensure you have the following installed on your machine:

- **[Terraform](https://developer.hashicorp.com/terraform/downloads)**
- **[Docker](https://www.docker.com/get-started/)**
- **[direnv](https://direnv.net/)**
- **[Node.js](https://nodejs.org/)**
- **[pnpm](https://pnpm.io/)**
- **[AWS CLI](https://aws.amazon.com/cli/)**
- **[TFLint](https://github.com/terraform-linters/tflint)**
- **[Lefthook](https://github.com/evilmartians/lefthook)**

## Installation Steps

1. **Clone the Repository**

   ```sh
   git clone https://github.com/Think-iT-Labs/root-capital-dbi-agents.git
   cd root-capital-dbi-agents
   ```

2. **Setup Environment Variables**

   ```sh
   cp .envrc.sample .envrc
   direnv allow
   ```

3. **Install Dependencies**

   ```sh
   pnpm install
   ```

4. **Install TFLint** For macOS

   ```sh
   brew install tflint
   ```

   For Linux

   ```sh
   curl -s https://raw.githubusercontent.com/terraform-linters/tflint/master/install_linux.sh | bash

   ```

5. **Install Lefthook**

   ```sh
   pnpm install lefthook
   ```

6. **Setup AWS Credentials** (if required for cloud resources)

   ```sh
   aws configure
   ```

   - Enter AWS Access Key, Secret Key, region, and output format.

7. **Verify Terraform Setup**

   ```sh
   terraform init
   terraform validate
   ```

8. **Run Development Server**
   ```sh
   pnpm dev run
   ```

## Docker Setup

1. **Build the Docker Image**
   Run the following command to build the image:

```sh
docker build -t dbi-agents-app .
```

2. **Run the Docker container**
   To start the container and expose the application on port 3000:

```sh
docker run -p 3000:3000 dbi-agents-app
```

## Development Standards

### Linting & Formatting

- **TypeScript Linting:**
  ```sh
  pnpm lint --fix
  ```
- **Terraform Linting:**
  ```sh
  tflint --recursive
  ```
- **Terraform Formatting:**
  ```sh
  terraform fmt
  ```

### Git Commit Hooks

We use **[Lefthook]** to enforce commit standards.
