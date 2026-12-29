#!/bin/bash
set -e

# Create config directory if it doesn't exist
export TALOSCONFIG_DIR="./test/configs/"
export TALOSCONFIG="./test/config"
mkdir -p $TALOSCONFIG_DIR

# Address the nodes by IP (first host of the subnets used in setup()) rather than
# by name. Talos generates the machine hostname, which ends up in the node's TLS
# certificate, so it does not match the container name and `-n <name>` fails
# certificate verification.
CLUSTER1_NODE="10.5.0.2"
CLUSTER2_NODE="10.6.0.2"

setup() {
    echo "Performing setup..."

    # Build talswitcher
    echo "========================================================================================="
    echo "Building talswitcher..."
    echo "========================================================================================="
    go build -o talswitcher

    # Set up talos clusters
    echo "========================================================================================="
    echo "Setting up Talos clusters..."
    echo "========================================================================================="
    talosctl cluster create docker --name=talos-cluster-1 --talosconfig-destination=$TALOSCONFIG_DIR/talos1.yaml --subnet=10.5.0.0/24 &
    local pid1=$!
    talosctl cluster create docker --name=talos-cluster-2 --talosconfig-destination=$TALOSCONFIG_DIR/talos2.yaml --subnet=10.6.0.0/24 &
    local pid2=$!

    # A bare `wait` always returns 0, hiding failed creates. Wait for both before
    # failing, so cleanup never races a create that is still running.
    local failed=0
    wait "$pid1" || { echo "Failed to create talos-cluster-1"; failed=1; }
    wait "$pid2" || { echo "Failed to create talos-cluster-2"; failed=1; }
    if [ "$failed" -ne 0 ]; then
        return 1
    fi

    echo "========================================================================================="
    echo "Setup completed."
    echo "========================================================================================="
}

cleanup() {
    echo "Performing cleanup..."

    # Stop and delete talos clusters
    echo "Stopping and deleting talos-cluster-1..."
    talosctl cluster destroy --name=talos-cluster-1 || true

    echo "Stopping and deleting talos-cluster-2..."
    talosctl cluster destroy --name=talos-cluster-2 || true

    # Remove config directory
    echo "Removing configs directory..."
    rm -rf ${TALOSCONFIG_DIR:?}/

    echo "Cleanup completed."
}

run_tests() {
    echo "========================================================================================="
    echo "Running tests..."
    echo "========================================================================================="

    echo "====> Switching to talos-cluster-1..."
    ./talswitcher context talos-cluster-1

    echo "====> Validating cluster switch to talos-cluster-1..."
    talosctl get members -n "$CLUSTER1_NODE"

    echo "====> Switching to talos-cluster-2..."
    ./talswitcher ctx talos-cluster-2

    echo "====> Validating cluster switch to talos-cluster-2..."
    talosctl get members -n "$CLUSTER2_NODE"

    echo "====> Attempting to list members of talos-cluster-1..."
    talosctl get members -n "$CLUSTER1_NODE" && exit 1 || echo "This was supposed to fail! We're good."

    echo "====> Switch to previous context..."
    ./talswitcher ctx -

    echo "====> Validating cluster switch to talos-cluster-1..."
    talosctl get members -n "$CLUSTER1_NODE"

    echo "========================================================================================="
    echo "Tests completed successfully!"
    echo "========================================================================================="
}

# Set up trap to ensure cleanup happens on exit
trap cleanup EXIT

# Main execution
echo "Starting E2E tests..."
setup
run_tests
echo "E2E tests completed successfully!"
