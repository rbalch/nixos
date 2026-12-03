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
    };
    # No webhook yet: alert exits 1 on bad nights. Once the file exists
    # (sudo install -m600 /dev/stdin /etc/bdongle/slack-webhook), set:
    #   slackWebhookFile = "/etc/bdongle/slack-webhook";
    slackWebhookFile = null;
  };
}
