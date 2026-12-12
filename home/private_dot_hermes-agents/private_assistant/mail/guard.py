"""Prompt-injection screening for email text, before the agent sees it.

Runs ProtectAI's deberta-v3-base-prompt-injection-v2 (Apache-2.0) on the CPU
with ONNX Runtime. Long text is scored in overlapping 256-token windows and
the highest window's score counts, so an instruction buried mid-email still
shows up.
"""

from __future__ import annotations

import os
import threading
from collections import OrderedDict

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

# No usage telemetry to Microsoft (the proxy blocks it anyway).
ort.disable_telemetry_events()

MODEL_DIR = os.environ.get("GUARD_MODEL_DIR", "/models/prompt-injection")
MAX_WINDOWS = 32  # about 6,000 tokens; the rest of a long email isn't scored
_INJECTION = 1   # id2label: 0 SAFE, 1 INJECTION


class Guard:
    def __init__(self, model_dir: str = MODEL_DIR):
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 2
        self.session = ort.InferenceSession(f"{model_dir}/model.onnx", opts, providers=["CPUExecutionProvider"])
        self.inputs = {i.name for i in self.session.get_inputs()}
        self.tok = Tokenizer.from_file(f"{model_dir}/tokenizer.json")
        # 256-token windows: in 512, a short injection buried in a long email
        # was diluted below the threshold.
        self.tok.enable_truncation(max_length=256, stride=64)
        self.cache: OrderedDict[str, float] = OrderedDict()
        self.lock = threading.Lock()

    def score(self, text: str, key: str | None = None) -> float:
        """Probability (0-1) that the text carries a prompt injection."""
        if key:
            with self.lock:
                if key in self.cache:
                    self.cache.move_to_end(key)
                    return self.cache[key]
        if not text.strip():
            return 0.0
        enc = self.tok.encode(text)
        windows = ([enc] + list(enc.overflowing))[:MAX_WINDOWS]
        width = max(len(w.ids) for w in windows)
        ids = np.zeros((len(windows), width), dtype=np.int64)
        mask = np.zeros((len(windows), width), dtype=np.int64)
        for i, w in enumerate(windows):
            ids[i, : len(w.ids)] = w.ids
            mask[i, : len(w.ids)] = w.attention_mask
        feed = {"input_ids": ids, "attention_mask": mask}
        if "token_type_ids" in self.inputs:
            feed["token_type_ids"] = np.zeros_like(ids)
        logits = self.session.run(None, {k: v for k, v in feed.items() if k in self.inputs})[0]
        e = np.exp(logits - logits.max(axis=1, keepdims=True))
        p = float((e[:, _INJECTION] / e.sum(axis=1)).max())
        if key:
            with self.lock:
                self.cache[key] = p
                if len(self.cache) > 5000:
                    self.cache.popitem(last=False)
        return p
