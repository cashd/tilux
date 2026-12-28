"""Tests for check/compare.py: python3 check/compare_test.py"""

import unittest

import compare

# A 1000 x 800 area. Workspace 1 has windows 11 and 12, workspace 2 has 21 and 22, each half of the area.
ON = {11: "11,0,0,500,800", 12: "12,500,0,500,800", 21: "21,0,0,500,800", 22: "22,500,0,500,800"}
OFF = {pid: f"{pid},999,799,500,800" for pid in ON}


def frames(time, *shown):
    return f"frames {time} " + " ".join(ON[pid] if pid in shown else OFF[pid] for pid in ON)


def run(*switch, to=2, gap=1.0, repeat=1):
    lines = ["windows 1 11 12", "windows 2 21 22", "idle 0 100 10000000", "idle 10000 101 12000000", "area 0 0 1000 800"]
    lines += ["warm-up 1", frames(1, 21, 22), "press 2", frames(3, 11, 12), "end 700 1", "before 1000 200 13000000"]
    for _ in range(repeat):
        lines += [f"switch {to}", *switch, f"end 1700 {gap}"]
    return compare.judge_run(compare.parse_run("\n".join([*lines, "after 1800 206 14000000"])))


class Switches(unittest.TestCase):
    def test_times_count_from_the_press(self):
        result = run(frames(999, 11, 12), "press 1000", frames(1010, 11, 12, 21), frames(1020, 11, 12, 21, 22), frames(1030, 21, 22))
        self.assertEqual((result["missed"], result["in_place"], result["done"], result["bare"]), (0, [20], [30], [0]))

    def test_desktop_showing(self):
        result = run(frames(999, 11, 12), "press 1000", frames(1010), frames(1025, 21), frames(1040, 21, 22))
        self.assertEqual((result["in_place"], result["done"], result["bare"]), ([40], [40], [30]))

    def test_a_window_that_moves_again_is_not_in_place(self):
        late = frames(1050, 21, 22).replace("21,0,0,500,800", "21,0,0,500,790")
        result = run(frames(999, 11, 12), "press 1000", frames(1010, 21, 22), late)
        self.assertEqual(result["in_place"], [50])

    def test_a_switch_that_does_not_happen(self):
        self.assertEqual(run(frames(999, 11, 12), "press 1000")["missed"], 1)

    def test_a_switch_to_the_workspace_that_is_already_there(self):
        self.assertEqual(run(frames(999, 21, 22), "press 1000")["missed"], 1)

    def test_an_old_window_that_stays(self):
        self.assertEqual(run(frames(999, 11, 12), "press 1000", frames(1010, 11, 21, 22))["missed"], 1)

    def test_a_window_that_is_not_on_the_screen_list(self):
        gone = "frames 1010 " + ON[21]
        self.assertEqual(run(frames(999, 11, 12), "press 1000", gone)["missed"], 1)


class Usage(unittest.TestCase):
    def test_processor_time_and_memory(self):
        result = run(frames(999, 11, 12), "press 1000", frames(1010, 21, 22), repeat=2)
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
    good = (frames(999, 11, 12), "press 1000", frames(1010, 21, 22))

    def summarize(self, tilux, aerospace):
        results = compare.summarize(self.about, {"tilux": tilux, "aerospace": aerospace})
        return results, compare.table(results)

    def test_good_runs(self):
        results, text = self.summarize([run(*self.good)] * 2, [run(*self.good)] * 2)
        self.assertEqual(results["problems"], [])
        self.assertEqual(results["metrics"]["done"]["tilux"], {"median": 10, "min": 10, "max": 10, "count": 2})
        self.assertIn("| Tilux 0.1.0 at abc1234 | AeroSpace 0.23.0-Beta |", text)
        self.assertIn("VirtualMac2,1", text)
        self.assertNotIn("Do not use", text)

    def test_reasons_not_to_use_them(self):
        missed = run(self.good[0], "press 1000")
        for tilux, aerospace, reason in [
            ([run(*self.good)], [missed], "1 of 1 switches did not end"),
            ([run(*self.good, gap=30)], [run(*self.good)], "too busy"),
            ([run(*self.good)] * 2, [run(*self.good)], "equally often"),
            ([run(*self.good)], [], "no runs"),
        ]:
            results, text = self.summarize(tilux, aerospace)
            self.assertIn(reason, " ".join(results["problems"]))
            self.assertIn("Do not use", text)


if __name__ == "__main__":
    unittest.main()
