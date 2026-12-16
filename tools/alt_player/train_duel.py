#!/usr/bin/env python3
"""Offline toy duel trainer for the alt-player event.

This is the first training harness, deliberately small and fast:

    observation = [self_hp, target_hp, distance / 8, goal_is_kill]
    actions     = [attack, flee]

Two experts are trained separately (survive and kill) because the first
experiments showed that a single network with a shared trunk learned to attack
in both goals. The event selects the expert for its objective. The game uses the
same four features and two actions; the existing monkey attack behavior does
the actual movement/attacks and the controller handles retreat. The opponent in
this environment always chases and attacks. This is a bootstrap policy, not a
model of every SS13 mechanic.

Run from the repository root:
    python tools/alt_player/train_duel.py

Outputs:
    voidcrew/modules/alt_player/policy.json
    tools/alt_player/visualizations/training_curves.png
    tools/alt_player/visualizations/replay_survive.gif
    tools/alt_player/visualizations/replay_kill.gif
"""
from __future__ import annotations

import argparse
import json
import random
from collections import deque
from pathlib import Path

import torch
from PIL import Image, ImageDraw, ImageFont
from torch import nn
from torch.distributions import Categorical

SEED = 20261216
HORIZON = 80
GOAL_SURVIVE = 0.0
GOAL_KILL = 1.0
OUTPUT = Path("voidcrew/modules/alt_player/policy.json")
VISUALIZATION_DIR = Path("tools/alt_player/visualizations")


class DuelEnv:
    def __init__(self, target_damage_range=(0.10, 0.22)):
        self.target_damage_range = target_damage_range
        self.self_hp = 1.0
        self.target_hp = 1.0
        self.distance = 0.5
        self.goal = GOAL_KILL
        self.step_count = 0

    def reset(self, goal: float):
        self.self_hp = random.uniform(0.35, 1.0)
        self.target_hp = random.uniform(0.35, 1.0)
        self.distance = random.uniform(0.15, 0.85)
        self.goal = goal
        self.step_count = 0
        return self.observation()

    def observation(self):
        return [
            max(0.0, min(1.0, self.self_hp)),
            max(0.0, min(1.0, self.target_hp)),
            max(0.0, min(1.0, self.distance)),
            self.goal,
        ]

    def step(self, action: int):
        """action: 0 = attack/advance, 1 = flee."""
        if action == 0:
            self.distance = max(0.0, self.distance - 0.14)
        else:
            self.distance = min(1.0, self.distance + 0.14)

        # The opponent chases unless the alternate has already opened the gap.
        if self.distance > 0.16:
            self.distance = max(0.16, self.distance - 0.08)

        if self.distance <= 0.16:
            if action == 0:
                self.target_hp -= random.uniform(0.05, 0.12)
            if self.target_hp > 0.0:
                self.self_hp -= random.uniform(*self.target_damage_range)

        self.step_count += 1

        if self.self_hp <= 0.0 and self.target_hp <= 0.0:
            return self.observation(), 0.0, True
        if self.self_hp <= 0.0:
            return self.observation(), -1.0, True
        if self.target_hp <= 0.0:
            return self.observation(), 1.0, True
        if self.step_count >= HORIZON:
            won = self.goal < 0.5
            return self.observation(), (1.0 if won else -1.0), True
        return self.observation(), 0.0, False


class Policy(nn.Module):
    def __init__(self, input_size: int = 4, hidden_size: int = 32):
        super().__init__()
        self.layers = nn.ModuleList(
            [
                nn.Linear(input_size, hidden_size),
                nn.Linear(hidden_size, hidden_size),
                nn.Linear(hidden_size, 2),
            ]
        )

    def forward(self, x):
        x = torch.relu(self.layers[0](x))
        x = torch.relu(self.layers[1](x))
        return self.layers[2](x)


def train_expert(goal: float, target_damage_range, episodes: int, seed: int):
    random.seed(seed)
    torch.manual_seed(seed)
    torch.set_num_threads(1)
    env = DuelEnv(target_damage_range)
    model = Policy()
    optimizer = torch.optim.Adam(model.parameters(), lr=2e-3)
    wins = losses = draws = 0
    recent_rewards = deque(maxlen=100)
    progress = []

    # One update per episode matches the first working experiment. The batched
    # variant collapsed to attack under the same seed.
    for episode in range(episodes):
        obs = env.reset(goal)
        episode_log_probs = []
        done = False
        reward = 0.0
        while not done:
            logits = model(torch.tensor(obs, dtype=torch.float32))
            distribution = Categorical(logits=logits)
            action = distribution.sample()
            episode_log_probs.append(distribution.log_prob(action))
            obs, reward, done = env.step(int(action.item()))
        if reward > 0:
            wins += 1
        elif reward < 0:
            losses += 1
        else:
            draws += 1
        recent_rewards.append(reward)
        if (episode + 1) % 100 == 0:
            progress.append(
                {
                    "episode": episode + 1,
                    "win_rate": sum(1 for value in recent_rewards if value > 0) / len(recent_rewards),
                    "avg_reward": sum(recent_rewards) / len(recent_rewards),
                }
            )
        loss = -(torch.stack(episode_log_probs) * reward).mean()
        optimizer.zero_grad()
        loss.backward()
        optimizer.step()
        if (episode + 1) % 500 == 0:
            print(
                f"  {'kill' if goal > 0.5 else 'survive'} "
                f"episodes={episode + 1} wins={wins} losses={losses} draws={draws}",
                flush=True,
            )

    model.eval()
    return model, {
        "episodes": episodes,
        "wins": wins,
        "losses": losses,
        "draws": draws,
        "seed": seed,
        "progress": progress,
    }


def export_layers(model):
    return [
        {
            "weights": layer.weight.detach().cpu().tolist(),
            "bias": layer.bias.detach().cpu().tolist(),
        }
        for layer in model.layers
    ]


# ---------------------------------------------------------------------------
# Visualization
# ---------------------------------------------------------------------------

BACKGROUND = "#0b0f14"
PANEL = "#111820"
GRID = "#2d333b"
TEXT = "#e6edf3"
MUTED = "#8b949e"
GREEN = "#3fb950"
RED = "#ff6b6b"
ORANGE = "#f0883e"
BLUE = "#58a6ff"
ALT_COLOR = "#39d0d8"


def load_font(size: int, bold: bool = False):
    candidates = (
        "C:/Windows/Fonts/segoeuib.ttf" if bold else "C:/Windows/Fonts/segoeui.ttf",
        "C:/Windows/Fonts/arialbd.ttf" if bold else "C:/Windows/Fonts/arial.ttf",
    )
    for candidate in candidates:
        try:
            return ImageFont.truetype(candidate, size)
        except OSError:
            continue
    return ImageFont.load_default()


def draw_chart(draw, box, title, progress, field, y_min, y_max, color, x_max, label_font, small_font):
    x0, y0, x1, y1 = box
    draw.rounded_rectangle(box, radius=6, fill=PANEL, outline=GRID)
    draw.text((x0 + 8, y0 - 24), title, fill=TEXT, font=label_font)
    for tick in range(5):
        fraction = tick / 4
        y = y1 - (y1 - y0 - 22) * fraction - 8
        draw.line((x0 + 4, y, x1 - 4, y), fill=GRID)
        value = y_min + (y_max - y_min) * fraction
        draw.text((x0 + 8, y + 2), f"{value:.2f}", fill=MUTED, font=small_font)
    if not progress:
        return
    points = []
    for entry in progress:
        x = x0 + 12 + (x1 - x0 - 24) * (entry["episode"] / x_max)
        y_value = (entry[field] - y_min) / (y_max - y_min)
        y = y1 - 8 - (y1 - y0 - 22) * y_value
        points.append((x, y))
    draw.line(points, fill=color, width=3)
    for point in points[-4:]:
        draw.ellipse((point[0] - 4, point[1] - 4, point[0] + 4, point[1] + 4), fill=color)
    draw.text((x0 + 12, y1 - 20), "episode", fill=MUTED, font=small_font)


def render_training_charts(training: dict, output_path: Path):
    width, height = 1460, 900
    image = Image.new("RGB", (width, height), BACKGROUND)
    draw = ImageDraw.Draw(image)
    title_font = load_font(28, bold=True)
    row_font = load_font(21, bold=True)
    label_font = load_font(15, bold=True)
    small_font = load_font(12)

    draw.text((42, 24), "Alt-player offline training — toy duel", fill=TEXT, font=title_font)
    draw.text(
        (42, 62),
        "Rolling metrics over the last 100 episodes. Survive is trained against a stronger opponent; kill against a weaker one.",
        fill=MUTED,
        font=small_font,
    )
    max_episode = max(
        entry["episode"]
        for expert in ("survive", "kill")
        for entry in training[expert]["progress"]
    )
    rows = (("survive", "SURVIVE EXPERT", ALT_COLOR), ("kill", "KILL EXPERT", ORANGE))
    for row_index, (expert, row_title, color) in enumerate(rows):
        top = 125 + row_index * 350
        draw.text((42, top), row_title, fill=TEXT, font=row_font)
        progress = training[expert]["progress"]
        final = progress[-1] if progress else {"win_rate": 0, "avg_reward": 0}
        draw.text(
            (250, top + 4),
            f"final rolling win rate: {final['win_rate']:.0%}   avg reward: {final['avg_reward']:+.2f}",
            fill=MUTED,
            font=label_font,
        )
        draw_chart(
            draw,
            (80, top + 52, 690, top + 280),
            "rolling win rate",
            progress,
            "win_rate",
            0.0,
            1.0,
            color,
            max_episode,
            label_font,
            small_font,
        )
        draw_chart(
            draw,
            (810, top + 52, 1420, top + 280),
            "rolling average reward",
            progress,
            "avg_reward",
            -1.0,
            1.0,
            color,
            max_episode,
            label_font,
            small_font,
        )
    draw.text(
        (42, 850),
        "This is the simplified training environment, not SS13 gameplay. The event itself is visualized only in-game.",
        fill=MUTED,
        font=small_font,
    )
    output_path.parent.mkdir(parents=True, exist_ok=True)
    image.save(output_path)


def simulate_episode(model, goal, target_damage_range, seed, record=False):
    random.seed(seed)
    env = DuelEnv(target_damage_range)
    obs = env.reset(goal)
    frames = [(obs, None, False, 0.0)] if record else []
    done = False
    reward = 0.0
    steps = 0
    while not done:
        with torch.no_grad():
            action = int(model(torch.tensor(obs, dtype=torch.float32)).argmax().item())
        obs, reward, done = env.step(action)
        steps += 1
        if record:
            frames.append((obs, action, done, reward))
    return reward, steps, frames


def pick_winning_seed(model, goal, target_damage_range, limit=200):
    for seed in range(limit):
        reward, _, _ = simulate_episode(model, goal, target_damage_range, seed)
        if reward > 0:
            return seed
    return 0


def render_replay_frame(obs, goal, action, done, reward, step_no, fonts):
    width, height = 760, 460
    image = Image.new("RGB", (width, height), BACKGROUND)
    draw = ImageDraw.Draw(image)
    title_font = fonts["title"]
    label_font = fonts["label"]
    body_font = fonts["body"]
    small_font = fonts["small"]
    goal_name = "KILL" if goal > 0.5 else "SURVIVE"
    goal_color = ORANGE if goal > 0.5 else ALT_COLOR

    draw.text((28, 14), "Alt-player offline toy duel replay", fill=TEXT, font=title_font)
    draw.text((28, 50), "NOT SS13 gameplay — simplified training environment", fill=MUTED, font=small_font)
    draw.text((720, 18), f"GOAL: {goal_name}", fill=goal_color, font=label_font, anchor="ra")
    draw.text((720, 42), f"step {step_no}", fill=MUTED, font=small_font, anchor="ra")

    alt_hp = max(0.0, min(1.0, obs[0]))
    target_hp = max(0.0, min(1.0, obs[1]))
    distance = max(0.0, min(1.0, obs[2]))
    draw.text((28, 78), "HOLOGRAM (alt)", fill=ALT_COLOR, font=label_font)
    draw.text((396, 78), "ORIGINAL (target)", fill=RED, font=label_font)
    for x, value, color in ((28, alt_hp, ALT_COLOR), (396, target_hp, RED)):
        draw.rounded_rectangle((x, 102, x + 336, 122), radius=5, fill=PANEL, outline=GRID)
        fill_width = int(max(0, 332 * value))
        if fill_width > 0:
            draw.rounded_rectangle((x + 2, 104, x + 2 + fill_width, 120), radius=4, fill=color)
        draw.text((x + 342, 104), f"{value:.0%}", fill=MUTED, font=small_font)

    arena_y = 252
    draw.line((64, arena_y, 696, arena_y), fill=GRID, width=2)
    alt_x = 120
    target_x = int(alt_x + 510 * distance)
    for x, label, color in ((alt_x, "A", ALT_COLOR), (target_x, "O", RED)):
        draw.ellipse((x - 25, arena_y - 25, x + 25, arena_y + 25), fill=PANEL, outline=color, width=4)
        draw.text((x, arena_y), label, fill=color, font=label_font, anchor="mm")
    draw.text((width // 2, arena_y + 40), f"distance: {distance:.2f} (toy units)", fill=MUTED, font=small_font, anchor="ma")

    if action is None:
        action_text = "policy choosing..."
        action_color = MUTED
    elif action == 0:
        action_text = "ACTION: ATTACK / ADVANCE"
        action_color = ORANGE
    else:
        action_text = "ACTION: RETREAT"
        action_color = BLUE
    draw.rounded_rectangle((206, 338, 554, 374), radius=8, fill=PANEL, outline=action_color)
    draw.text((width // 2, 356), action_text, fill=action_color, font=body_font, anchor="mm")

    if done:
        if reward > 0:
            result = "SURVIVE EXPERT SURVIVED" if goal < 0.5 else "KILL EXPERT: TARGET DOWN"
            result_color = GREEN
        elif reward < 0:
            result = "HOLOGRAM LOST THE DUEL"
            result_color = RED
        else:
            result = "DRAW"
            result_color = MUTED
        draw.rounded_rectangle((206, 390, 554, 426), radius=8, fill=PANEL, outline=result_color)
        draw.text((width // 2, 408), result, fill=result_color, font=label_font, anchor="mm")
    return image


def render_replay_gif(model, goal, target_damage_range, output_path: Path):
    seed = pick_winning_seed(model, goal, target_damage_range)
    reward, steps, states = simulate_episode(model, goal, target_damage_range, seed, record=True)
    fonts = {
        "title": load_font(20, bold=True),
        "label": load_font(15, bold=True),
        "body": load_font(14),
        "small": load_font(12),
    }
    frames = []
    for index, (obs, action, done, episode_reward) in enumerate(states):
        frames.append(
            render_replay_frame(obs, goal, action, done, episode_reward, index, fonts).convert(
                "P", palette=Image.ADAPTIVE, colors=128
            )
        )
    frames += [frames[-1]] * 6
    output_path.parent.mkdir(parents=True, exist_ok=True)
    frames[0].save(
        output_path,
        save_all=True,
        append_images=frames[1:],
        duration=120,
        loop=0,
        optimize=True,
    )
    return reward, steps, seed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-visuals", action="store_true", help="train only; skip PNG/GIF generation")
    args = parser.parse_args()

    models = {}
    training = {}
    # A strong opponent makes retreat the reliable survival choice.
    models["survive"], training["survive"] = train_expert(GOAL_SURVIVE, (0.10, 0.22), 3000, SEED)
    # A weaker opponent gives the agent a realistic chance to finish a fight.
    models["kill"], training["kill"] = train_expert(GOAL_KILL, (0.05, 0.12), 3000, SEED + 1)

    print("Deterministic policy samples (goal, self_hp, target_hp, distance -> action):")
    with torch.no_grad():
        for goal, key in ((GOAL_KILL, "kill"), (GOAL_SURVIVE, "survive")):
            for hp in (1.0, 0.6, 0.25):
                for dist in (0.2, 0.6):
                    obs = [hp, 1.0, dist, goal]
                    logits = models[key](torch.tensor(obs, dtype=torch.float32))
                    action = int(logits.argmax().item())
                    print(key, hp, dist, "->", "attack" if action == 0 else "flee")

    payload = {
        "version": 2,
        "input_size": 4,
        "output_size": 2,
        "models": {
            "survive": {"layers": export_layers(models["survive"])},
            "kill": {"layers": export_layers(models["kill"])},
        },
        "training": {
            **training,
            "features": ["self_hp", "target_hp", "distance_over_8", "goal_is_kill"],
            "actions": ["attack", "flee"],
        },
    }
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"wrote {OUTPUT} ({OUTPUT.stat().st_size} bytes)")

    if not args.no_visuals:
        render_training_charts(training, VISUALIZATION_DIR / "training_curves.png")
        print(f"wrote {VISUALIZATION_DIR / 'training_curves.png'}")
        replays = (
            ("survive", GOAL_SURVIVE, (0.10, 0.22)),
            ("kill", GOAL_KILL, (0.05, 0.12)),
        )
        for key, goal, target_damage_range in replays:
            path = VISUALIZATION_DIR / f"replay_{key}.gif"
            reward, steps, seed = render_replay_gif(models[key], goal, target_damage_range, path)
            print(f"wrote {path} (seed={seed}, steps={steps}, reward={reward:+.0f})")


if __name__ == "__main__":
    main()
