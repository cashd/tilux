"""Works out the results of scripts/compare.sh from what check/compare.m wrote down.

    python3 check/compare.py build/compare

Reads about.txt and runs/PAIR-APP.txt, and writes summary.md and results.json next to them. It ends with 1 when
the results should not be used, and says why. It treats both apps the same.
"""

import json
import pathlib
import statistics
import sys

APPS = {"tilux": "Tilux", "aerospace": "AeroSpace"}
COLUMNS, ROWS = 64, 40
# How much of the display may differ before it counts: a parked window leaves a sliver on the screen.
SLIVER = 0.02
# How far apart the typical switches of two runs of one app may be, as a factor. More means that something else
# than the app decided the result.
LARGEST_DRIFT = 1.5


def parse_frames(words):
    frames = {}
    for word in words:
        pid, x, y, width, height = (int(part) for part in word.split(","))
        frames[pid] = (x, y, width, height)
    return frames


def parse_run(text):
    """One run: which windows are on which workspace, the readings while idle, and every switch."""
    run = {"workspaces": {}, "idle": [], "switches": [], "area": None}
    moves = []
    switch = None
    for line in text.splitlines():
        kind, *words = line.split()
        if kind == "windows":
            run["workspaces"][int(words[0])] = {int(pid) for pid in words[1:]}
        elif kind == "area":
            run["area"] = tuple(int(word) for word in words)
        elif kind in ("idle", "before", "after"):
            usage = {"time": float(words[0]), "cpu": float(words[1]), "footprint": int(words[2])}
            if kind == "idle":
                run["idle"].append(usage)
            else:
                run[kind] = usage
        elif kind in ("warm-up", "switch"):
            switch = {"to": int(words[0]), "states": []}
            if kind == "switch":
                run["switches"].append(switch)
        elif kind == "frames":
            switch["states"].append((float(words[0]), parse_frames(words[1:])))
        elif kind == "press":
            switch["press"] = float(words[0])
        elif kind == "moved":
            moves.append((float(words[0]), parse_frames(words[1:])))
        else:
            raise ValueError(f"unknown line: {line}")
    moves.sort(key=lambda move: move[0])
    for switch in run["switches"]:
        # From what macOS said before the press, through every move the windows wrote down.
        first, (switch["end"], switch["reported"]) = switch["states"]
        switch["states"] = [first]
        for time, frame in moves:
            if switch["press"] <= time <= switch["end"]:
                switch["states"].append((time, switch["states"][-1][1] | frame))
    return run


def covered(frames, area):
    """Which points of the area are under one of the windows."""
    left, top, width, height = area
    points = set()
    for column in range(COLUMNS):
        x = left + width * (column + 0.5) / COLUMNS
        for row in range(ROWS):
            y = top + height * (row + 0.5) / ROWS
            if any(fx <= x < fx + fw and fy <= y < fy + fh for fx, fy, fw, fh in frames):
                points.add((column, row))
    return points


def judge_switch(switch, run):
    """Times from the key press, in milliseconds, or None when the switch did not happen.

    in_place: every window of the new workspace is where it stays.
    done:     the windows of the old workspace are gone as well.
    bare:     how long less of the display was under windows than afterwards, so that the desktop showed.
    """
    arriving = run["workspaces"][switch["to"]]
    share = 1 / (COLUMNS * ROWS)
    # A window that macOS shows elsewhere than the window itself says cannot be timed.
    for pid in arriving:
        said, reported = switch["states"][-1][1].get(pid), switch["reported"].get(pid)
        if not said or not reported or any(abs(a - b) > 1 for a, b in zip(said, reported)):
            return None
    states = []
    for time, frames in switch["states"]:
        new = covered([frame for pid, frame in frames.items() if pid in arriving], run["area"])
        old = covered([frame for pid, frame in frames.items() if pid not in arriving], run["area"])
        places = {pid: frames.get(pid) for pid in arriving}
        states.append({"time": time, "places": places, "new": len(new) * share, "old": len(old) * share, "any": len(new | old) * share})
    first, last = states[0], states[-1]
    if last["new"] < 0.8 or last["old"] > SLIVER or first["old"] < 0.8:
        return None

    def since(settled):
        """When it became true and stayed true."""
        time = None
        for state in states:
            if not settled(state):
                time = None
            elif time is None:
                time = state["time"]
        return time - switch["press"]

    bare = 0
    for state, following in zip(states, [state["time"] for state in states[1:]] + [switch["end"]]):
        if state["any"] < last["any"] - SLIVER:
            bare += following - max(state["time"], switch["press"])
    return {
        "in_place": since(lambda state: state["places"] == last["places"]),
        "done": since(lambda state: state["places"] == last["places"] and state["old"] <= SLIVER),
        "bare": bare,
    }


def judge_run(run):
    judged = [judge_switch(switch, run) for switch in run["switches"]]
    good = [switch for switch in judged if switch]
    idle, before, after = run["idle"], run["before"], run["after"]
    return {
        "missed": len(judged) - len(good),
        "in_place": [switch["in_place"] for switch in good],
        "done": [switch["done"] for switch in good],
        "bare": [switch["bare"] for switch in good],
        "memory": [usage["footprint"] / 1e6 for usage in idle],
        "memory_after": [after["footprint"] / 1e6],
        "cpu_idle": [100 * (idle[-1]["cpu"] - idle[0]["cpu"]) / (idle[-1]["time"] - idle[0]["time"])],
        "cpu_switch": [(after["cpu"] - before["cpu"]) / len(judged)],
    }


METRICS = [
    ("in_place", "Switch: key press until the new windows are in place", "ms"),
    ("done", "Switch: key press until the old windows are gone too", "ms"),
    ("bare", "Desktop showing during a switch", "ms"),
    ("cpu_switch", "Processor time per switch", "ms"),
    ("cpu_idle", "Processor use while idle", "% of a core"),
    ("memory", "Memory while idle (footprint)", "MB"),
    ("memory_after", "Memory after the switches (footprint)", "MB"),
]
SIZES = [("app", "App"), ("zip", "App, zipped"), ("program", "Program, Apple silicon part")]


def spread(values):
    return {"median": statistics.median(values), "min": min(values), "max": max(values), "count": len(values)}


def summarize(about_text, runs):
    """`runs` maps an app to its judged runs. Returns the results, with the reasons not to use them."""
    about, sizes = {}, {app: {} for app in APPS}
    for line in about_text.splitlines():
        kind, key, value = line.split(maxsplit=2)
        if kind == "about":
            about[key] = value
        else:
            name, size = value.split()
            sizes[key][name] = int(size)
    problems, metrics = [], {}
    for app, name in APPS.items():
        if not runs[app]:
            problems.append(f"{name} has no runs.")
            continue
        for number, run in enumerate(runs[app], 1):
            total = run["missed"] + len(run["done"])
            if run["missed"]:
                problems.append(f"{name}, run {number}: {run['missed']} of {total} switches did not end with the right windows on the screen.")
        typical = [statistics.median(run["done"]) for run in runs[app] if run["done"]]
        if typical and max(typical) > min(typical) * LARGEST_DRIFT:
            problems.append(f"{name}: a typical switch took {min(typical):.1f} ms in one run and {max(typical):.1f} ms in another.")
    if len({len(runs[app]) for app in APPS}) > 1:
        problems.append("The apps did not run equally often.")
    for key, _, unit in METRICS:
        values = {app: [value for run in runs[app] for value in run[key]] for app in APPS}
        metrics[key] = {"unit": unit, **{app: spread(values[app]) if values[app] else None for app in APPS}}
    return {"about": about, "problems": problems, "metrics": metrics, "sizes": sizes, "runs": runs}


def table(results):
    def cell(value):
        if value is None:
            return "none"
        digits = 3 if value["max"] < 1 else 1
        return f"{value['median']:.{digits}f} ({value['min']:.{digits}f} to {value['max']:.{digits}f}, n = {value['count']})"

    about = results["about"]
    lines = ["# Tilux and AeroSpace on the same Mac", ""]
    if results["problems"]:
        lines += ["**Do not use these results:**", "", *(f"- {problem}" for problem in results["problems"]), ""]
    lines += ["Median, with the lowest and highest value and the number of samples.", ""]
    lines += [f"| | Tilux {about['tilux']} | AeroSpace {about['aerospace']} |", "| --- | --- | --- |"]
    for key, title, unit in METRICS:
        metric = results["metrics"][key]
        lines.append(f"| {title}, {unit} | {cell(metric['tilux'])} | {cell(metric['aerospace'])} |")
    for key, title in SIZES:
        lines.append(f"| {title}, bytes | {results['sizes']['tilux'][key]:,} | {results['sizes']['aerospace'][key]:,} |")
    lines += [
        "",
        f"{about['model']}, {about['chip']}, macOS {about['macos']}. {about['windows']} plain windows on {about['workspaces']} workspaces.",
        "",
        "Times are for when the test windows were moved, not for pixels on the display. "
        "The processor time is that of the window manager alone, not what it causes in macOS or other apps.",
    ]
    return "\n".join(lines) + "\n"


def main(folder):
    runs = {app: [] for app in APPS}
    for app in APPS:
        files = sorted((folder / "runs").glob(f"*-{app}.txt"), key=lambda file: int(file.name.split("-")[0]))
        runs[app] = [judge_run(parse_run(file.read_text())) for file in files]
    results = summarize((folder / "about.txt").read_text(), runs)
    (folder / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    summary = table(results)
    (folder / "summary.md").write_text(summary)
    print(summary)
    return 1 if results["problems"] else 0


if __name__ == "__main__":
    sys.exit(main(pathlib.Path(sys.argv[1])))
