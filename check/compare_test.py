"""Tests for check/compare.py: python3 check/compare_test.py"""

import unittest

import compare

# A 1000 x 800 area. Workspace 1 has windows 11 and 12, workspace 2 has 21 and 22, each half of the area.
ON = {11: "11,0,0,500,800", 12: "12,500,0,500,800", 21: "21,0,0,500,800", 22: "22,500,0,500,800"}
OFF = {pid: f"{pid},999,799,500,800" for pid in ON}


def frames(time, *shown):
    return f"frames {time} " + " ".join(ON[pid] if pid in shown else OFF[pid] for pid in ON)


def come(time, pid):
    return f"moved {time} {ON[pid]}"


def go(time, pid):
    return f"moved {time} {OFF[pid]}"


def switch(*moves, before=(11, 12), after=(21, 22), start=1000):
    """One switch to workspace 2, and the moves that the windows wrote down."""
    return ["switch 2", frames(start - 1, *before), f"press {start}", frames(start + 700, *after)], list(moves)


def run(*switches):
    lines = ["windows 1 11 12", "windows 2 21 22", "idle 0 100 10000000", "idle 10000 101 12000000", "area 0 0 1000 800"]
    lines += ["warm-up 1", frames(1, 21, 22), "press 2", frames(700, 11, 12), "before 900 200 13000000"]
    for seen, _ in switches:
        lines += seen
    lines.append("after 9000 206 14000000")
    # Each window has its own file, so the moves are not in the order of time.
    for _, moves in switches:
        lines += reversed(moves)
    return compare.judge_run(compare.parse_run("\n".join(lines)))


def good(start=1000, took=10):
    return switch(come(start + 5, 21), come(start + 5, 22), go(start + took, 11), go(start + took, 12), start=start)


class Switches(unittest.TestCase):
    def test_times_count_from_the_press(self):
        result = run(switch(come(1010, 21), come(1020, 22), go(1025, 11), go(1030, 12)))
        self.assertEqual((result["missed"], result["in_place"], result["done"], result["bare"]), (0, [20], [30], [0]))

    def test_desktop_showing(self):
        result = run(switch(go(1010, 11), go(1010, 12), come(1025, 21), come(1040, 22)))
        self.assertEqual((result["in_place"], result["done"], result["bare"]), ([40], [40], [30]))

    def test_a_window_that_moves_again_is_not_in_place(self):
        early = "moved 1010 21,0,0,500,790"
        result = run(switch(early, come(1010, 22), go(1015, 11), go(1015, 12), come(1050, 21)))
        self.assertEqual(result["in_place"], [50])

    def test_moves_of_other_switches_do_not_count(self):
        result = run(good(), good(start=3000, took=20))
        self.assertEqual((result["missed"], result["done"]), (0, [10, 20]))

    def test_a_switch_that_does_not_happen(self):
        self.assertEqual(run(switch(after=(11, 12)))["missed"], 1)

    def test_a_switch_to_the_workspace_that_is_already_there(self):
        self.assertEqual(run(switch(before=(21, 22)))["missed"], 1)

    def test_an_old_window_that_stays(self):
        self.assertEqual(run(switch(come(1010, 21), come(1010, 22), go(1015, 12), after=(11, 21, 22)))["missed"], 1)

    def test_a_window_that_macos_shows_elsewhere(self):
        self.assertEqual(run(switch(*good()[1], after=(21,)))["missed"], 1)


class Usage(unittest.TestCase):
    def test_processor_time_and_memory(self):
        result = run(good(), good(start=3000))
        self.assertEqual(result["memory"], [10, 12])
        self.assertEqual(result["memory_after"], [14])
        self.assertAlmostEqual(result["cpu_idle"][0], 0.01)
        self.assertAlmostEqual(result["cpu_switch"][0], 3)


class Summary(unittest.TestCase):
    about = "\n".join(
        ["about tilux 0.1.0 at abc1234", "about aerospace 0.23.0-Beta", "about model VirtualMac2,1", "about chip Apple M1 (Virtual), 3 cores, 7 GB"]
        + ["about macos 27.0 (26A1)", "about windows 4", "about workspaces 2"]
        + [f"size {app} {name} 1000" for app in compare.APPS for name in ("app", "zip", "program")]
    )

    def summarize(self, tilux, aerospace):
        results = compare.summarize(self.about, {"tilux": tilux, "aerospace": aerospace})
        return results, compare.table(results)

    def test_good_runs(self):
        results, text = self.summarize([run(good())] * 2, [run(good())] * 2)
        self.assertEqual(results["problems"], [])
        self.assertEqual(results["metrics"]["done"]["tilux"], {"median": 10, "min": 10, "max": 10, "count": 2})
        self.assertIn("| Tilux 0.1.0 at abc1234 | AeroSpace 0.23.0-Beta |", text)
        self.assertIn("VirtualMac2,1", text)
        self.assertNotIn("Do not use", text)

    def test_reasons_not_to_use_them(self):
        missed = run(switch(after=(11, 12)))
        for tilux, aerospace, reason in [
            ([run(good())], [missed], "1 of 1 switches did not end"),
            ([run(good(took=100)), run(good(took=200))], [run(good())] * 2, "100.0 ms in one run and 200.0 ms in another"),
            ([run(good())] * 2, [run(good())], "equally often"),
            ([run(good())], [], "no runs"),
        ]:
            results, text = self.summarize(tilux, aerospace)
            self.assertIn(reason, " ".join(results["problems"]))
            self.assertIn("Do not use", text)


if __name__ == "__main__":
    unittest.main()
