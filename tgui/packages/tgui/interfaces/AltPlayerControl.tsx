import { useBackend } from '../backend';
import {
  Box,
  Button,
  Dropdown,
  LabeledList,
  NoticeBox,
  NumberInput,
  Section,
  Stack,
} from 'tgui-core/components';
import { Window } from '../layouts';

type Option = {
  value: string;
  name: string;
};

type Arena = {
  index: number;
  map: string;
  episodes_done: number;
  episodes_total: number;
  active: boolean;
  goal: string;
  owner_wins: number;
  alt_wins: number;
  draws: number;
};

type Live = {
  owner: string;
  goal: string;
  finished: boolean;
};

type Control = {
  arena: number;
  side: string;
  role: string;
  steps: number;
};

type Data = {
  policy: {
    episodes: number;
    kill_episodes: number;
    survive_episodes: number;
    kill_teacher: boolean;
    survive_teacher: boolean;
    teacher_episodes: number;
  };
  settings: {
    map_choice: string;
    arena_count: number;
    episodes: number;
    episode_duration: number;
    target_ckey: string;
    goal_choice: string;
  };
  maps: Option[];
  players: Option[];
  max_arenas: number;
  active_arenas: number;
  notice: string;
  arenas: Arena[];
  live: Live | null;
  controlled: Control | null;
};

const goalOptions: Option[] = [
  { value: 'random', name: 'Random' },
  { value: 'kill', name: 'Kill' },
  { value: 'survive', name: 'Survive' },
];

export function AltPlayerControl(props) {
  const { act, data } = useBackend<Data>();
  const {
    policy,
    settings,
    maps,
    players,
    max_arenas,
    active_arenas,
    notice,
    arenas,
    live,
    controlled,
  } = data;

  return (
    <Window title="Alt-Player Control" width={760} height={760} theme="admin">
      <Window.Content scrollable>
        {!!notice && <NoticeBox>{notice}</NoticeBox>}

        <Section title="Policy">
          <LabeledList>
            <LabeledList.Item label="Training episodes">
              {policy.episodes}
            </LabeledList.Item>
            <LabeledList.Item label="Kill role episodes">
              {policy.kill_episodes}
            </LabeledList.Item>
            <LabeledList.Item label="Survive role episodes">
              {policy.survive_episodes}
            </LabeledList.Item>
            <LabeledList.Item label="Heuristic warm-up">
              kill{' '}
              {policy.kill_teacher
                ? `on (${policy.kill_episodes}/${policy.teacher_episodes})`
                : 'done'}
              , survive{' '}
              {policy.survive_teacher
                ? `on (${policy.survive_episodes}/${policy.teacher_episodes})`
                : 'done'}
            </LabeledList.Item>
          </LabeledList>
          <Stack mt={1}>
            <Stack.Item>
              <Button icon="sync" onClick={() => act('reload_weights')}>
                Reload weights
              </Button>
            </Stack.Item>
            <Stack.Item>
              <Button
                icon="dice"
                color="bad"
                onClick={() => act('reset_weights')}
              >
                Reset both roles
              </Button>
            </Stack.Item>
            <Stack.Item>
              <Button icon="save" onClick={() => act('save_weights')}>
                Save weights
              </Button>
            </Stack.Item>
          </Stack>
        </Section>

        {controlled && (
          <Section title="Demonstration">
            <NoticeBox info>
              You control arena #{controlled.arena} ({controlled.side},{' '}
              {controlled.role}). {controlled.steps} actions recorded. Move with
              normal movement keys and click the opponent to attack; the role
              learns by imitation at episode end.
            </NoticeBox>
            <Button
              icon="person-walking"
              onClick={() => act('release_control')}
            >
              Release control
            </Button>
          </Section>
        )}

        <Section title="Training">
          <LabeledList>
            <LabeledList.Item label="Map">
              <Dropdown
                selected={settings.map_choice}
                options={maps}
                onSelected={(value) => act('set_map', { value })}
              />
            </LabeledList.Item>
            <LabeledList.Item label="Arenas to start">
              <NumberInput
                value={settings.arena_count}
                minValue={1}
                maxValue={max_arenas}
                step={1}
                onChange={(value) => act('set_arena_count', { value })}
              />
              <Box inline ml={1}>
                {active_arenas} active / {max_arenas} max
              </Box>
            </LabeledList.Item>
            <LabeledList.Item label="Episodes per arena">
              <NumberInput
                value={settings.episodes}
                minValue={1}
                maxValue={999}
                step={1}
                onChange={(value) => act('set_episodes', { value })}
              />
            </LabeledList.Item>
            <LabeledList.Item label="Episode duration (s)">
              <NumberInput
                value={settings.episode_duration}
                minValue={5}
                maxValue={300}
                step={5}
                onChange={(value) => act('set_duration', { value })}
              />
            </LabeledList.Item>
          </LabeledList>
          <Stack mt={1}>
            <Stack.Item>
              <Button
                icon="play"
                color="good"
                onClick={() => act('start_training')}
              >
                Start training
              </Button>
            </Stack.Item>
            <Stack.Item>
              <Button icon="stop" color="bad" onClick={() => act('stop_all')}>
                Stop all arenas
              </Button>
            </Stack.Item>
          </Stack>
        </Section>

        <Section title="Active arenas">
          {!arenas.length && <Box>No training arenas are running.</Box>}
          {arenas.map((arena) => (
            <Section
              key={arena.index}
              level={2}
              title={`#${arena.index} — ${arena.map}`}
            >
              <LabeledList>
                <LabeledList.Item label="Progress">
                  {arena.episodes_done} / {arena.episodes_total}
                </LabeledList.Item>
                <LabeledList.Item label="Alt goal">
                  {arena.goal}
                </LabeledList.Item>
                <LabeledList.Item label="Wins">
                  owner {arena.owner_wins}, hologram {arena.alt_wins}, draws{' '}
                  {arena.draws}
                </LabeledList.Item>
              </LabeledList>
              <Stack mt={1}>
                <Stack.Item>
                  <Button
                    icon="crosshairs"
                    onClick={() => act('jump_arena', { index: arena.index })}
                  >
                    Jump
                  </Button>
                </Stack.Item>
                <Stack.Item>
                  <Button
                    icon="stop"
                    color="bad"
                    onClick={() => act('stop_arena', { index: arena.index })}
                  >
                    Stop
                  </Button>
                </Stack.Item>
                <Stack.Item>
                  <Button
                    icon="gamepad"
                    color="good"
                    onClick={() =>
                      act('take_control', {
                        index: arena.index,
                        side: 'owner',
                      })
                    }
                  >
                    Play owner
                  </Button>
                </Stack.Item>
                <Stack.Item>
                  <Button
                    icon="gamepad"
                    color="good"
                    onClick={() =>
                      act('take_control', {
                        index: arena.index,
                        side: 'alt',
                      })
                    }
                  >
                    Play alt
                  </Button>
                </Stack.Item>
              </Stack>
            </Section>
          ))}
        </Section>

        <Section title="Live duel">
          {live ? (
            <>
              <NoticeBox info>
                Live duel: {live.owner} — alt goal {live.goal}
              </NoticeBox>
              <Button
                icon="stop"
                color="bad"
                onClick={() => act('stop_live')}
              >
                Stop live duel
              </Button>
            </>
          ) : (
            <>
              <LabeledList>
                <LabeledList.Item label="Target">
                  <Dropdown
                    selected={settings.target_ckey}
                    options={players}
                    onSelected={(value) =>
                      act('set_target', { value })
                    }
                  />
                </LabeledList.Item>
                <LabeledList.Item label="Alt goal">
                  <Dropdown
                    selected={settings.goal_choice}
                    options={goalOptions}
                    onSelected={(value) => act('set_goal', { value })}
                  />
                </LabeledList.Item>
              </LabeledList>
              <Button
                icon="play"
                color="good"
                disabled={!settings.target_ckey}
                onClick={() => act('start_live')}
              >
                Start live duel
              </Button>
            </>
          )}
        </Section>
      </Window.Content>
    </Window>
  );
}
