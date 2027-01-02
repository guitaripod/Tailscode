#!/usr/bin/env python3
"""Write what the painter's tests check against, from the libraries the model was published for.

    cd ~/Dev/coreai-models && uv run python <repo>/scripts/device-image/fixtures.py \\
        <repo>/TailscodeCore/Tests/TailscodeOnDeviceTests/Painter
"""
import json
import sys
import unicodedata
from pathlib import Path

import torch
from diffusers import FlowMatchEulerDiscreteScheduler
from diffusers.pipelines.flux2.pipeline_flux2_klein import compute_empirical_mu
from huggingface_hub import hf_hub_download
from transformers import AutoTokenizer

import words

MODEL = "black-forest-labs/FLUX.2-klein-4B"
PROMPTS = [
    "a red fox in snow",
    'a neon sign that reads "OPEN LATE", 24/7!!  wet street',
    "Kissa istuu ikkunalla, Jyv\u00e4skyl\u00e4 \u2014 y\u00f6ll\u00e4",
    "\u5317\u6d77\u9053\u306e\u96ea\u666f\u8272\u3068\u8d64\u3044\u9ce5\u5c45",
    "it's the baker's 3rd loaf; they've won\n\n\tagain  \n",
    "caf\u00e9 cafe\u0301 na\u00efve \U0001f98a\U0001f469\u200d\U0001f3a8 50% off",
    "",
]


def said(tokenizer, prompt):
    turn = [{"role": "user", "content": prompt}]
    text = tokenizer.apply_chat_template(turn, tokenize=False, add_generation_prompt=True, enable_thinking=False)
    return text, tokenizer(text)["input_ids"]


def levels(steps, tokens):
    scheduler = FlowMatchEulerDiscreteScheduler.from_pretrained(MODEL, subfolder="scheduler")
    sigmas = [1 - step / steps for step in range(steps)]
    scheduler.set_timesteps(sigmas=sigmas, mu=compute_empirical_mu(tokens, steps))
    return scheduler.sigmas.tolist()


def main(folder):
    folder.mkdir(parents=True, exist_ok=True)
    tokenizer = AutoTokenizer.from_pretrained(MODEL, subfolder="tokenizer")
    turns = [said(tokenizer, prompt) for prompt in PROMPTS]
    everything = unicodedata.normalize("NFC", "".join(text for text, _ in turns))
    words.main(hf_hub_download(MODEL, "tokenizer/tokenizer.json"), folder / "words.bin", everything)
    noise = {}
    for seed in (0, 7, 2**32 - 1):
        drawn = torch.randn(1024 * 128, generator=torch.Generator().manual_seed(seed))
        noise[str(seed)] = {"first": drawn[:20].tolist(), "last": drawn[-20:].tolist(), "sum": drawn.double().sum().item()}
    reference = {
        "prompts": [{"prompt": prompt, "ids": ids} for prompt, (_, ids) in zip(PROMPTS, turns)],
        "noise": noise,
        "levels": {str(steps): levels(steps, 1024) for steps in (2, 4)},
    }
    (folder / "reference.json").write_text(json.dumps(reference, ensure_ascii=False, indent=1) + "\n")


main(Path(sys.argv[1]))
