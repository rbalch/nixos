# Kokoro text-to-speech server (Kokoro-FastAPI) on the system Docker daemon.
# Serves an OpenAI-style /v1/audio/speech endpoint and a voice-testing web UI
# at http://127.0.0.1:8880/web. The `speak` command in users/ryan/default.nix
# is its client.
#
# Requires nvidia.nix: the GPU reaches the container through CDI, not a named
# runtime. The model takes roughly 1-2 GB of VRAM while the container runs.
#
# The image is pinned by digest. To update, pull a newer tag, read its digest
# with `docker image inspect <image> --format '{{index .RepoDigests 0}}'`,
# and replace the reference below.
{ ... }:

{
  virtualisation.oci-containers = {
    backend = "docker";
    containers.kokoro = {
      image = "ghcr.io/remsky/kokoro-fastapi-gpu:v0.10.0@sha256:f027cfc59d7ae3cb283365248b3177c68d36bc5701c1385783a285262316687b";
      # Loopback only; nothing else on the network needs this server.
      ports = [ "127.0.0.1:8880:8880" ];
      extraOptions = [ "--device=nvidia.com/gpu=all" ];
    };
  };
}
