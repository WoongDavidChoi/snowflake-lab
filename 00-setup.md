# 0. Setup: install the CLI and connect

Install the Snowflake CLI on a Mac, connect to an account, and run a first SQL statement.

## At a glance

```text
Mac terminal
  └─ snow sql ...  →  connection "lab" in config.toml  →  Snowflake account (AWS Sydney)
                          └─ browser login the first time, saved token afterwards
```

Snowflake is a cloud service, so there is no server to install. The Mac only needs the CLI that sends commands.

| Step | Command | What it does |
|---|---|---|
| 0-1 | `brew install` | Installs the CLI |
| 0-2 | `snow --version` | Checks the installation |
| 0-3 | `snow connection add` | Saves the connection settings |
| 0-4 | `snow connection test` | Logs in and checks the connection |
| 0-5 | `snow sql -q` | Runs a first SQL statement |

## 0-1. Install the CLI

Install the Snowflake CLI on the Mac. Every later step uses its `snow` command.

**Input**

```bash
# Install the Snowflake CLI with Homebrew
brew install snowflake-cli
```

**Output** (last part)

```text
==> Installing snowflake-cli
==> Pouring snowflake-cli--3.36.0.arm64_tahoe.bottle.tar.gz
🍺  /opt/homebrew/Cellar/snowflake-cli/3.36.0: 6,668 files, 188.1MB
==> Caveats
zsh completions have been installed to:
  /opt/homebrew/share/zsh/site-functions
```

**Explanation**

Homebrew installed Snowflake CLI 3.36.0 together with the packages it needs. The `snow` command is now available in the terminal.

## 0-2. Check the installation

Check that the `snow` command runs and which version is installed.

**Input**

```bash
# Print the installed CLI version
snow --version
```

**Output**

```text
Snowflake CLI version: 3.36.0
```

**Explanation**

A version number means that the `snow` command is ready. Nothing has connected to the account yet.

## 0-3. Save the connection settings

Save the account, user, and login method under the name `lab`, so that they do not have to be entered every time.

**Input**

```bash
# Save the connection settings under the name 'lab'
#   --account         : account identifier (organization-account)
#   --user            : login name
#   --authenticator   : login method. OAUTH_AUTHORIZATION_CODE = log in with a browser
#   --warehouse       : default compute resource
#   --role            : default role
#   --client-store-temporary-credential : save the login token to avoid logging in every time
#   --default         : use this connection when -c is omitted
#   --no-interactive  : do not ask for the remaining settings
snow connection add --connection-name lab \
  --account <ORG>-<ACCOUNT> --user <USER> \
  --authenticator OAUTH_AUTHORIZATION_CODE \
  --warehouse COMPUTE_WH --role ACCOUNTADMIN \
  --client-store-temporary-credential --default --no-interactive
```

Replace `<ORG>-<ACCOUNT>` and `<USER>` with your own values.

**Output**

```text
Wrote new connection lab to /Users/<USER>/Library/Application Support/snowflake/config.toml
```

**Explanation**

This command only writes a file. It succeeds even if a value is wrong, so check the connection in the next step. With browser login, `config.toml` contains no password.

`ACCOUNTADMIN` has every permission. It is convenient for a lab, but it should not be the everyday role in real work (scenario 8).

## 0-4. Test the connection

Log in with the saved settings and check that the connection works.

**Input**

```bash
# Log in with the default connection (lab). A browser opens the first time
snow connection test
```

**Output**

```text
+----------------------------------------------------------+
| key             | value                                  |
|-----------------+----------------------------------------|
| Connection name | lab                                    |
| Status          | OK                                     |
| Host            | <ORG>-<ACCOUNT>.snowflakecomputing.com |
| Account         | <ORG>-<ACCOUNT>                        |
| User            | <USER>                                 |
| Role            | ACCOUNTADMIN                           |
| Database        | not set                                |
| Warehouse       | COMPUTE_WH                             |
+----------------------------------------------------------+
```

**Explanation**

`Status` is `OK`, so the connection works. The browser shows `Your identity was confirmed and propagated to Snowflake...`, and that window can be closed. `Database` is `not set` because none has been chosen yet.

## 0-5. Run a first SQL statement

Send one line of SQL from the terminal to see the logged-in user and the region of the account.

**Input**

```bash
# -q : run the SQL that follows, then exit
#   CURRENT_USER()   : the user who is logged in
#   CURRENT_REGION() : the cloud and region of the account
snow sql -q "SELECT CURRENT_USER(), CURRENT_REGION()"
```

**Output**

```text
SELECT CURRENT_USER(), CURRENT_REGION()
+--------------------------------------+
| CURRENT_USER()  | CURRENT_REGION()   |
|-----------------+--------------------|
| <USER>          | AWS_AP_SOUTHEAST_2 |
+--------------------------------------+
```

**Explanation**

`AWS_AP_SOUTHEAST_2` is the AWS Sydney region. The saved token was used, so no browser opened, and the command took about 2 seconds.

There are three ways to pass SQL. The rest of this lab mostly uses `-i`.
- `-q "SQL"`: one line of SQL
- `-f file.sql`: SQL saved in a file
- `-i <<'SQL' ... SQL`: several lines of SQL. The output shows each statement, without its comments, followed by its result.

---

[Contents](README.md) | [Next](01-architecture.md)
