#!/usr/bin/env ruby

require "fileutils"

FileUtils.copy("/shared/dev_sudo_access", "/etc/sudoers.d/90-dev-user")

unless File.exist?("/home/dev/.ssh")
  puts "Preparing home dir"
  FileUtils.chown("dev", "dev", "/home/dev")
  system("find", "/home/dev-sample/", "-mindepth", "1", "-maxdepth", "1", "-exec", "cp", "-rp", "{}", "/home/dev/", ";")
end

[
  "/home/dev/.codex",
  "/home/dev/.claude",
  "/home/dev/.gemini",
  "/home/dev/.config",
  "/home/dev/.config/claude",
  "/home/dev/.config/opencode"
].each do |config_dir_path|
  next unless File.directory?(config_dir_path)

  FileUtils.chown("dev", "dev", config_dir_path)
end

unless File.exist?("/shared/ssh/authorized_keys")
  puts "Copying sample authorized_keys since none exists"
  FileUtils.copy("/shared/ssh/authorized_keys.example", "/shared/ssh/authorized_keys")
end

puts "Fixing SSH permissions"
FileUtils.chown("dev", "dev", ["/home/dev/.ssh/authorized_keys", "/home/dev/.ssh/config"])
File.chmod(0600, "/home/dev/.ssh/authorized_keys") if File.exist?("/home/dev/.ssh/authorized_keys")
File.chmod(0600, "/home/dev/.ssh/config") if File.exist?("/home/dev/.ssh/config")

puts "Installing SSHD config"

unless File.exist?("/shared/ssh/sshd_config")
  puts "Copying sample SSHD config since none exists"
  FileUtils.copy("/etc/ssh/sshd_config.original", "/shared/ssh/sshd_config")
end

File.unlink("/etc/ssh/sshd_config") if File.exist?("/etc/ssh/sshd_config")

unless File.exist?("/shared/ssh/config")
  puts "Copying sample SSH config since none exists"
  FileUtils.copy("/shared/ssh/config.example", "/shared/ssh/config")
end

shared_sshd_file_path = "/shared/ssh/sshd_config"
etc_sshd_file_path = "/etc/ssh/sshd_config"

if !File.exist?(etc_sshd_file_path) || File.size(shared_sshd_file_path) != File.size(etc_sshd_file_path)
  puts "Copying #{shared_sshd_file_path} to #{etc_sshd_file_path}"
  FileUtils.copy(shared_sshd_file_path, etc_sshd_file_path)
end

if !File.exist?("/var/run/sshd")
  puts "Missing /var/run/sshd - creating"
  Dir.mkdir("/var/run/sshd")
  system("chmod 0755 /var/run/sshd")
end

compose_environment_file_path = "/shared/profile"

if File.exist?(compose_environment_file_path)
  puts "Installing custom profile"

  profile_path = "/home/dev/.profile"
  FileUtils.touch(profile_path) unless File.exist?(profile_path)
  profile_content = File.read(profile_path)

  unless profile_content.include?(". #{compose_environment_file_path}")
    profile_content << "\n\n. #{compose_environment_file_path}"
    File.open(profile_path, "w") do |fp|
      fp.write(profile_content)
    end
  end
end

File.chmod(0600, "/etc/ssh/sshd_config")

puts "Starting logging"
system("/etc/init.d/syslog-ng start")

# The agent daemons have to come up with the container rather than with the
# first interactive session, and sshd below takes over as PID 1, so they are
# spawned here and left to the container's own init. The uid/gid options go in
# the trailing options hash - in the leading hash they would only be environment
# variables and the child would stay root. HOME is named explicitly because the
# spawn inherits root's HOME and both CLIs resolve their config from HOME.
puts "Starting agent daemons"
Process.spawn(
  {"HOME" => "/home/dev", "USER" => "dev"},
  "/bin/sh", "/shared/scripts/agent-daemons.sh",
  :uid => 1000, :gid => 1000
)

puts "Running SSH daemon with debugging"
system("/usr/sbin/sshd -D")
