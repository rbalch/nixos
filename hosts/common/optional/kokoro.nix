# Kokoro text-to-speech server (Kokoro-FastAPI) on the system Docker daemon.
# Serves an OpenAI-style /v1/audio/speech endpoint and a voice-testing web UI
# at http://127.0.0.1:8880/web. The `speak` command in users/ryan/default.nix
# is its client; Home Manager installs it on any host that imports this module.
#
# Hosts with the NVIDIA container toolkit (nvidia.nix) run the GPU image and
# reach the GPU through CDI; it holds about 0.9 GB of VRAM. Other hosts run
# the CPU image, which is still faster than real time but adds a little delay
# before speech starts and keeps roughly 1-2 GB of RAM in use.
#
# The container does not start at boot: on cortex its VRAM competes with
# hyprlock's 8K lock surface (EGL_BAD_ALLOC leaves a dead lock screen), and
# speech is used rarely. Start it when needed and stop it afterwards:
#   sudo systemctl start docker-kokoro   # first start takes a few seconds
#   sudo systemctl stop docker-kokoro
#
# Both images are pinned by digest to the same release. To update, read the
# new digests with
#   skopeo inspect --raw docker://ghcr.io/remsky/kokoro-fastapi-{cpu,gpu}:<tag> | sha256sum
# and replace both references below.
{ config, lib, ... }:

let
    gpu = config.hardware.nvidia-container-toolkit.enable;
in {
    virtualisation.oci-containers = {
        backend = "docker";
        containers.kokoro = {
            autoStart = false;
            image =
                if gpu
                then "ghcr.io/remsky/kokoro-fastapi-gpu:v0.10.0@sha256:f027cfc59d7ae3cb283365248b3177c68d36bc5701c1385783a285262316687b"
                else "ghcr.io/remsky/kokoro-fastapi-cpu:v0.10.0@sha256:f54c5960c2b9387f6349080a9944f8bc7e8cdb98a4ef9238cb0b0f9ff9795f44";
            # Loopback only; nothing else on the network needs this server.
            ports = [ "127.0.0.1:8880:8880" ];
            extraOptions = lib.optionals gpu [ "--device=nvidia.com/gpu=all" ];
        };
    };
}
