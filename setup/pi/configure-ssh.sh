#!/bin/bash -eu

setup_progress "configuring ssh"

# If requested, add the desired SSH public key into /root/.ssh/authorized_keys
if [ -n "${SSH_ROOT_PUBLIC_KEY:-}" ]
then
  ssh_dir='/root/.ssh'
  mkdir -p $ssh_dir
  echo "${SSH_ROOT_PUBLIC_KEY}" > "${ssh_dir}/authorized_keys"
fi

# If requested, set the default user's password from a crypt(3) hash
# (e.g. made with "openssl passwd -6"), so the image's stock password stops
# working. Password login itself stays as configured.
if [ -n "${PI_PASSWORD_HASH:-}" ]
then
  if [[ "$PI_PASSWORD_HASH" != \$* ]]
  then
    setup_progress "PI_PASSWORD_HASH is not a crypt hash (it should start with \$6\$), not changing the password"
  else
    pwuser=$(awk -F : '$3 == 1000 {print $1}' /etc/passwd)
    if [ -n "$pwuser" ]
    then
      usermod -p "$PI_PASSWORD_HASH" "$pwuser"
      setup_progress "set password for user $pwuser from PI_PASSWORD_HASH"
    else
      setup_progress "no default user (uid 1000) found, PI_PASSWORD_HASH not applied"
    fi
  fi
fi

# If requested, disable SSH Password Authentication
if [ "${SSH_DISABLE_PASSWORD_AUTHENTICATION:-false}" = "true" ]
then
  sed -i 's/#PasswordAuthentication yes/PasswordAuthentication no/' '/etc/ssh/sshd_config'
  systemctl reload sshd
fi

setup_progress "done configuring ssh"
