#!/usr/bin/env python3
"""Create the initial two-role spatial policy used by the arena and live duel.

The shape must match voidcrew/modules/alt_player/alt_player_training_policy.dm:
    observation = 11 scalar features + 5x5 egocentric walkability grid
    actions     = 8 movement directions, attack, wait

Two independent role models are initialized: kill and survive. This is
intentionally untrained random weights. The in-game REINFORCE loop updates each
role's last layer from real arena episodes.
"""
from __future__ import annotations

import json
import random
from pathlib import Path

SEED = 20261216
INPUT_SIZE = 36
OUTPUT_SIZE = 10
HIDDEN = (32, 32)
OUTPUT_PATH = Path("voidcrew/modules/alt_player/training_policy.json")


def random_layer(fan_in: int, fan_out: int, scale: float):
    return {
        "weights": [
            [random.uniform(-scale, scale) for _ in range(fan_in)]
            for _ in range(fan_out)
        ],
        "bias": [0.0 for _ in range(fan_out)],
    }


def random_model(seed_offset: int):
    random.seed(SEED + seed_offset)
    layers = [
        random_layer(INPUT_SIZE, HIDDEN[0], 0.35),
        random_layer(HIDDEN[0], HIDDEN[1], 0.35),
        # Keep the initial action distribution close to uniform.
        random_layer(HIDDEN[1], OUTPUT_SIZE, 0.05),
    ]
    return {"layers": layers, "episodes": 0}


def main():
    payload = {
        "version": 2,
        "input_size": INPUT_SIZE,
        "output_size": OUTPUT_SIZE,
        "models": {
            "kill": random_model(0),
            "survive": random_model(1),
        },
        "training": {"episodes": 0},
    }
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_PATH.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"wrote {OUTPUT_PATH} ({OUTPUT_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
