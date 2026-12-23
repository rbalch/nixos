{ inputs, ... }:

# braindongle on brain-dongle: hourly `bdongle pull` (01:00-06:00) from each
# host below, then ingest at 03:00 (db migrate, ingest, alert).
# Source and module: github:rbalch/brain-dongle, pinned in flake.nix.
# Collection is pull-only: other hosts install nothing. ssh:// pulls run as
# ryan with ryan's own ~/.ssh, so each needs a key that works with no agent.
# Reads the `braindongle` database from postgres.nix by peer auth as ryan.
# The archive joins the restic `home` job (backup.nix).
{
  imports = [ inputs.brain-dongle.nixosModules.ingest ];

  services.bdongle-ingest = {
    enable = true;
    hosts = {
      brain-dongle.pull = "local";
      cortex.pull = "ssh://cortex";
      sparq-hd.pull = "ssh://sparq-hd";
      # Work machine: off at weekends. Five-field cron, local time. While it
      # matches, pull skips the host and alert does not count it as silent.
      sparq-hd.skip = [ "* * * * sat,sun" ];
    };
    # Secrets (slack_bot_token, slack_app_token, serve_token) live in this
    # root-only 0600 file, made by hand; never put them in Nix. systemd hands
    # the file only to the units that need it, with LoadCredential.
    secretsFile = "/etc/bdongle/secrets.toml";
    slackChannel = "C0CNX6C4B42"; # #brain-dongle
    # Slack member IDs the bot answers. With this set, the module adds the
    # always-on bdongle-slack service (Socket Mode, outbound only).
    slackAllowedUsers = [ "UAAS6DL5A" ];
    # Nightly `bdongle embed` (04:00, after ingest) against the vLLM server
    # on dgx. Set both or neither; the module asserts it.
    embedUrl = "http://dgx.braindongle.com:8082/v1/";
    embedModel = "Qwen3-Embedding-8B";
    # Nightly `bdongle dream` (04:30 until 07:00, then a Slack recap)
    # against the LLM server on dgx. Set both or neither; needs the embedder.
    llmUrl = "http://dgx.braindongle.com:8081/v1/";
    llmModel = "inkling-2-mini";
    # The dream and `bdongle lessons requalify` have the LLM judge a lesson's
    # evidence before it goes live. Needs llmUrl and llmModel.
    judge = true;
    # bdongle serve (/prime and MCP) on port 8765. The firewall opens it on
    # tailscale0 only. Clients send serve_token from ~/.config/bdongle/token.
    serve = true;
    # Observe Codex approval requests from enrolled hosts.
    approvals = true;
    approvalsLive = false;
    decisionUrl = "http://dgx:8083";
    approvalTailscalePeer = "nJrvMVQi7211CNTRL";
    decisionModel = "nemotron-3.5-decision-8b";
  };
}
