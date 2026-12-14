#!/usr/bin/env bash
#
# qwen4_vllm_serve.sh -- serve Qwen4-35B-A3B-FP8 on vLLM, OpenAI API on
# 127.0.0.1:8000 (model id "qwen4"), in a Docker container named "qwen4".
# Copied to and run ON a fleet GPU box, not locally; see
# claude_tmux_session/model-serving.md. Extra args pass through to vllm serve.
#
# A100 is sm80: it has no native FP8 compute, so the FP8 weights run
# weight-only through the Marlin kernel, and the KV cache is fp8_e4m3 (the
# official recipe's nvfp4 KV needs a Blackwell GPU). On an H100/H200 these two
# flags can go (native FP8); nothing else changes.
set -euo pipefail
docker rm -f qwen4 2>/dev/null || true
exec docker run -d --name qwen4 --restart unless-stopped --gpus all --ipc host \
  -p 127.0.0.1:8000:8000 -e HF_HUB_OFFLINE=1 \
  -v "$HOME/.cache/huggingface:/root/.cache/huggingface" \
  vllm/vllm-openai:qwen4 \
  --model Qwen/Qwen4-35B-A3B-FP8 --served-model-name qwen4 --trust-remote-code \
  --max-model-len 262144 --max-num-seqs 8 --gpu-memory-utilization 0.92 \
  --kv-cache-dtype fp8_e4m3 --moe-backend marlin --enable-prefix-caching \
  --enable-auto-tool-choice --tool-call-parser qwen4 --reasoning-parser qwen4 \
  --speculative-config '{"method":"mtp","num_speculative_tokens":2}' \
  "$@"
