{ config, database, passwordFile }:
{
  description = "Provision ${database} database and login";
  requires = [ "postgresql.service" ];
  after = [ "postgresql.service" "sops-install-secrets.service" ];
  serviceConfig = (import ../network-sandbox.nix) // {
    Type = "oneshot";
    RemainAfterExit = true;
    User = "postgres";
    Group = "postgres";
    LoadCredential = [ "db-password:${passwordFile}" ];
    RestrictAddressFamilies = [ "AF_UNIX" ];
    LimitCORE = 0;
  };
  script = ''
    set -euo pipefail
    DB_PASS="$(cat "$CREDENTIALS_DIRECTORY/db-password")"
    [[ -n "$DB_PASS" && "$DB_PASS" != *$'\n'* && "$DB_PASS" != *$'\r'* ]] || exit 1
    export DB_PASS
    # keep the password out of argv and let postgres quote it
    ${config.services.postgresql.package}/bin/psql -X -d postgres -v ON_ERROR_STOP=1 -v db=${database} <<'SQL'
    SET log_statement = 'none';
    SET log_min_error_statement = 'panic';
    SET password_encryption = 'scram-sha-256';
    \getenv password DB_PASS
    SELECT format('CREATE ROLE %I LOGIN', :'db')
    WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'db')
    \gexec
    SELECT format('CREATE DATABASE %I OWNER %I', :'db', :'db')
    WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'db')
    \gexec
    GRANT ALL PRIVILEGES ON DATABASE :"db" TO :"db";
    ALTER ROLE :"db" LOGIN PASSWORD :'password';
    SQL
  '';
}
