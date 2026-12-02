{ config, lib, pkgs, ... }:

# PostgreSQL + pgvector for braindongle (~/code/braindongle), the store for
# agent transcripts, shell history and lessons. Everything that talks to it
# (ingest, MCP server, bdongle CLI) runs on this box, so it listens on the
# Unix socket and localhost only. Open it to the tailnet only if an
# off-box client needs it.
#
# Major version is pinned: a nixpkgs bump to a new major leaves the old data
# dir unable to start. Upgrade on purpose (pg_upgrade or dump/restore), then
# change the pin.
#
#   psql braindongle              # as ryan, peer auth, no password
#
# Backups: postgresqlBackup dumps nightly to local disk at 01:30. The
# existing restic job (backup.nix, 02:00) picks the dump up and stores it on
# the UNAS with dedup and its own retention, so only changed chunks travel.
#
#   sudo restic-home restore latest --target /tmp/restore --include /var/backup/postgresql
#   zstd -dc /tmp/restore/var/backup/postgresql/braindongle.sql.zstd | psql braindongle
{
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_18;
    extensions = ps: [ ps.pgvector ];
    enableTCPIP = false;
    # braindongle_test: throwaway DB for the test suite; never backed up.
    ensureDatabases = [ "braindongle" "braindongle_test" ];
    ensureUsers = [
      {
        name = "ryan";
        ensureDBOwnership = false;
      }
    ];
  };

  # pgvector is not a trusted extension, so a superuser must create it; the
  # setup unit runs as postgres. Also hand the database to ryan (the role
  # name differs from the database name, so ensureDBOwnership cannot).
  # Both statements are idempotent and run on every start.
  systemd.services.postgresql-setup.script = lib.mkAfter ''
    psql -d braindongle -v ON_ERROR_STOP=1 -c 'CREATE EXTENSION IF NOT EXISTS vector'
    psql -d postgres -v ON_ERROR_STOP=1 -c 'ALTER DATABASE braindongle OWNER TO ryan'
    psql -d braindongle -v ON_ERROR_STOP=1 -c 'ALTER SCHEMA public OWNER TO ryan'
    psql -d braindongle_test -v ON_ERROR_STOP=1 -c 'CREATE EXTENSION IF NOT EXISTS vector'
    psql -d postgres -v ON_ERROR_STOP=1 -c 'ALTER DATABASE braindongle_test OWNER TO ryan'
    psql -d braindongle_test -v ON_ERROR_STOP=1 -c 'ALTER SCHEMA public OWNER TO ryan'
  '';

  services.postgresqlBackup = {
    enable = true;
    databases = [ "braindongle" ];
    compression = "zstd";
    startAt = "*-*-* 01:30:00";
  };

  # Brain-dongle only: add the dump folder to the shared restic job.
  services.restic.backups.home.paths = [ config.services.postgresqlBackup.location ];
}
