# Self-hosted coding-agent model stack (pi + Qwen4 on vLLM)

Run a local coding agent against an open-weight model served on a fleet GPU box:
the `pi` CLI on any machine talks to **Qwen4-35B-A3B** served by **vLLM** on a
fleet GPU VM, over an ssh tunnel. Three pieces — client, server, tunnel — set up
below. This is the serving half; `scripts/setup_user_symlinks.d/agents.sh` is the
authority for how `pi` itself is installed and configured.

## Why this shape

- **Qwen4-35B-A3B** is the strongest open-weight coding model that fits one 80 GB
  GPU today (3B active params, so it is also fast). FP8 weights are ~60 GB, leaving
  room for a long-context KV cache; BF16 (~114 GB) does not fit.
- **pi** drives it because its prompt and tool set are small and it speaks the plain
  OpenAI chat API, so it runs well on a self-hosted model. Claude Code and Codex
  assume their vendor's API and heavier prompts.
- **vLLM** (not llama.cpp) for the Qwen4 tool-call and reasoning parsers, which are
  what make agent tool calls parse reliably, plus prefix caching so each agent turn
  only re-reads new tokens.

## Server — vLLM on a fleet GPU box

The launch is `scripts/qwen4_vllm_serve.sh`, copied to and run on the GPU box (it is
a remote-run artifact; the repo copy is the durable source, since the box's own copy
is lost when the VM is rebuilt). It serves the OpenAI API on the box's
`127.0.0.1:8000`, model id `qwen4`, in a container named `qwen4` that restarts with
docker. The script header explains the A100-specific flags (`--kv-cache-dtype
fp8_e4m3`, `--moe-backend marlin`) and what changes on an H100/H200.

First time on a box, fetch the image and weights (both large; ~60 GB of weights):

```bash
docker pull vllm/vllm-openai:qwen4
uvx --from 'huggingface_hub[cli]' hf download Qwen/Qwen4-35B-A3B-FP8
```

Then copy the script over and run it:

```bash
scp scripts/qwen4_vllm_serve.sh <gpu-vm>:qwen4/serve.sh
ssh <gpu-vm> 'bash ~/qwen4/serve.sh'      # (re)start; ~3-4 min to healthy
ssh <gpu-vm> 'docker logs -f qwen4'       # watch startup / requests
```

Fleet GPU-box prerequisites (MIG-after-deallocate trap, docker cgroup driver,
accounting mode) are in `fleet.md`; apply those before the first run.

## Client — pi and the model entry

`pi` is installed by the dotfiles install (agents.sh). The `vllm/qwen4` model is
defined in `home/.pi/agent/models.json`: endpoint `http://127.0.0.1:8000/v1`,
Qwen's recommended sampling params, and pi's thinking levels mapped to Qwen4's
(`off`, `low`, `high`, `xhigh`). It carries a dummy `apiKey` because pi requires one
even though vLLM takes no key.

```bash
cd ~/path/to/project
pi --model vllm/qwen4:high        # :high is the thinking level Qwen recommends for agents
```

## Tunnel — reaching the box's localhost

The server binds the box's loopback only, so nothing off the box can reach it
without ssh. Each client machine forwards its own `127.0.0.1:8000` to the box. This
is machine-local (it names a host, which this public repo must not), so it is not in
the repo — set it up by hand per machine:

```bash
# transient, drops on reboot:
ssh -N -L 127.0.0.1:8000:127.0.0.1:8000 <gpu-vm>
# or as a self-restarting user unit:
systemd-run --user --unit=qwen4-tunnel -p Restart=always -p RestartSec=5 \
  ssh -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 \
  -L 127.0.0.1:8000:127.0.0.1:8000 <gpu-vm>
```

Check it with `systemctl --user is-active qwen4-tunnel` before starting pi.

## Verify end to end

```bash
curl -s http://127.0.0.1:8000/v1/models            # lists "qwen4"
pi --model vllm/qwen4:high -p 'reply with the single word PONG'
```
