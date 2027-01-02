#!/usr/bin/env python3
"""Export FLUX.2 [klein] 4B for the chip in a phone: klein.py <out folder> <part> [--size WxH] [--slice N]

Parts are painter, encoder1, encoder2, decoder and eye. The painter has a function for every length of
text it reads when it paints from words (w64, w160, w512) and when it paints from a picture too (e64,
e160), which it reads at half the size of the one it paints. All of them share one set of weights, and
each holds working memory of its own for as long as the file is open, so there is none that is not
worth it: 64 is a sentence, 160 what Enhance writes, and 512 all the model was taught to read.

The text encoder is in two halves. A part takes twice its size in address space while it is opened, and
a whole encoder does not fit an app beside an open painter, which then had to be let go of and read in
again for every new prompt.
--slice keeps every Nth of the painter's blocks, which paints nothing and costs exactly that share of
a step, for timing a device that has no room for the rest. Run through `export.sh`.
"""
import argparse
import logging
from pathlib import Path

import torch
from coreai_models.diffusion import flux2, gpu, pipeline
from coreai_models.diffusion.presets import get_preset

MODEL = "black-forest-labs/FLUX.2-klein-4B"
WORDS = [64, 160, 512]
EDIT_WORDS = [64, 160]
HEARD = (9, 18, 27)
HALFWAY = 12
TIME = 10.0
HALF = torch.float16


class Painter(torch.nn.Module):
    """The transformer with its places baked in, answering only for the picture it paints."""

    def __init__(self, model, width, height, words, edits):
        super().__init__()
        self.model = model
        self.count = width * height
        places = [grid(width, height)]
        if edits:
            places.append(grid(width // 2, height // 2, TIME))
        self.register_buffer("places", torch.cat(places), persistent=False)
        self.register_buffer("order", flux2._text_position_ids(words, 4)[0], persistent=False)

    def forward(self, canvas, words, time):
        painted = self.model(
            hidden_states=canvas, encoder_hidden_states=words, timestep=time, guidance=None,
            img_ids=self.places, txt_ids=self.order).sample
        return painted[:, : self.count]


def grid(width, height, time=0.0):
    rows, columns = torch.meshgrid(
        torch.arange(height, dtype=torch.float32), torch.arange(width, dtype=torch.float32), indexing="ij")
    places = torch.zeros(width * height, 4)
    places[:, 0] = time
    places[:, 1] = rows.reshape(-1)
    places[:, 2] = columns.reshape(-1)
    return places


def squeeze(wrapper, model, trace):
    pipeline._quantize_component_weights(wrapper, model, trace, get_preset("4bit")["config"], set())


def painter(width, height, slice_):
    from diffusers import Flux2Transformer2DModel

    model = Flux2Transformer2DModel.from_pretrained(MODEL, subfolder="transformer", torch_dtype=HALF).eval()
    if slice_ > 1:
        model.transformer_blocks = model.transformer_blocks[::slice_]
        model.single_transformer_blocks = model.single_transformer_blocks[::slice_]

    def asked(width, height, words, edits):
        tokens = width * height + (width // 2 * (height // 2) if edits else 0)
        return (
            torch.randn(1, tokens, 128, dtype=HALF),
            torch.randn(1, words, model.config.joint_attention_dim, dtype=HALF),
            torch.tensor([0.5], dtype=HALF),
        )

    squeeze(Painter(model, 8, 8, 64, False), model, asked(8, 8, 64, False))
    shape = (width // 16, height // 16)
    wanted = [(f"w{words}", words, False) for words in WORDS] + [(f"e{words}", words, True) for words in EDIT_WORDS]
    functions = [(name, Painter(model, *shape, words, edits), asked(*shape, words, edits)) for name, words, edits in wanted]
    return gpu.export_multifunction(functions, ("canvas", "words", "time"), ("flow",))


class Encoder(torch.nn.Module):
    """A run of the text encoder's layers, and what the painter is told of them along the way."""

    def __init__(self, model, layers):
        super().__init__()
        self.config = model.config
        self.start = layers.start
        self.embed = model.model.embed_tokens if layers.start == 0 else None
        self.layers = torch.nn.ModuleList(model.model.layers[layers.start : layers.stop])
        self.turns = model.model.rotary_emb

    def forward(self, said, mask):
        from transformers.masking_utils import create_causal_mask

        width = self.config.hidden_size
        heard = [] if self.embed else list(said.split(width, dim=-1))
        state = self.embed(said) if self.embed else heard.pop()
        order = torch.arange(state.shape[1], device=state.device).unsqueeze(0)
        sight = create_causal_mask(
            config=self.config, inputs_embeds=state, attention_mask=mask, past_key_values=None, position_ids=order)
        turns = self.turns(state, order)
        for index, layer in enumerate(self.layers, self.start + 1):
            state = layer(state, attention_mask=sight, position_embeddings=turns, position_ids=order, use_cache=False)
            if index in HEARD:
                heard.append(state)
        return torch.cat(heard if index == HEARD[-1] else [*heard, state], dim=-1)


def encoder(layers):
    from transformers import Qwen3ForCausalLM

    model = Qwen3ForCausalLM.from_pretrained(MODEL, subfolder="text_encoder", torch_dtype=HALF).eval()
    half = Encoder(model, layers)
    told = sum(depth <= layers.start for depth in HEARD) + 1

    def asked(words):
        said = (
            torch.zeros(1, words, dtype=torch.long) if layers.start == 0
            else torch.randn(1, words, told * model.config.hidden_size, dtype=HALF))
        return said, torch.ones(1, words, dtype=torch.long)

    squeeze(half, half, asked(64))
    functions = [(f"w{words}", half, asked(words)) for words in WORDS]
    return gpu.export_multifunction(functions, ("said", "mask"), ("words",))


def encoder1(*_):
    return encoder(range(0, HALFWAY))


def encoder2(*_):
    return encoder(range(HALFWAY, HEARD[-1]))


def autoencoder():
    from diffusers import AutoencoderKLFlux2

    return AutoencoderKLFlux2.from_pretrained(MODEL, subfolder="vae", torch_dtype=HALF).eval()


def decoder(width, height, _):
    wrapper = flux2.Flux2VAEDecoderWrapper(autoencoder())
    latents = torch.randn(1, 32, height // 8, width // 8, dtype=HALF)
    return gpu.export_multifunction([("main", wrapper, (latents,))], ("latents",), ("planes",))


def eye(width, height, _):
    wrapper = flux2.Flux2VAEEncoderWrapper(autoencoder())
    planes = torch.randn(1, 3, height // 2, width // 2, dtype=HALF)
    return gpu.export_multifunction([("main", wrapper, (planes,))], ("planes",), ("latents",))


def main():
    logging.basicConfig(level=logging.INFO)
    options = argparse.ArgumentParser()
    options.add_argument("out", type=Path)
    options.add_argument("part", choices=["painter", "encoder1", "encoder2", "decoder", "eye"])
    options.add_argument("--size", default="512x512")
    options.add_argument("--slice", type=int, default=1)
    asked = options.parse_args()
    asked.out.mkdir(parents=True, exist_ok=True)
    with torch.no_grad():
        program = globals()[asked.part](*map(int, asked.size.split("x")), asked.slice)
    name = asked.part.capitalize()
    pipeline._save_program(program, asked.out / f"{name}.aimodel", asked.out, MODEL, name)


main()
