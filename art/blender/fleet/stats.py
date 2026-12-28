"""Writes resources/ships/<id>_stats.tres from accelerations instead of raw newtons, so handling is easy to compare.

    python3 art/blender/fleet/stats.py
"""

import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "game", "resources", "ships")
# The Marlin for comparison: 14 t, 30 m/s2 forward, 90/65/120 deg/s.
SHIPS = {
    "jackal": dict(name="Jackal", t=11, fwd=27, rev=15, lat=15, up=16, down=13, v=(205, 60, 70, 70), boost=370, boost_k=2.4,
                   rate=(80, 60, 130), acc=(240, 180, 380), fa=(0.38, 0.11), drain=30, regen=10, throttle=0.8),
    "mule": dict(name="Mule", t=420, fwd=9, rev=6, lat=4, up=4.5, down=4, v=(150, 40, 30, 30), boost=240, boost_k=1.8,
                 rate=(22, 20, 28), acc=(28, 24, 36), fa=(0.9, 0.30), drain=18, regen=6, throttle=0.4),
    "burrow": dict(name="Burrow", t=380, fwd=9.5, rev=9, lat=6, up=6.5, down=6, v=(140, 60, 40, 40), boost=220, boost_k=1.8,
                   rate=(26, 24, 32), acc=(34, 30, 42), fa=(0.8, 0.26), drain=18, regen=6, throttle=0.45),
    "warden": dict(name="Warden", t=310, fwd=17, rev=10, lat=9, up=9, down=8, v=(190, 60, 50, 50), boost=320, boost_k=2.0,
                   rate=(42, 34, 50), acc=(80, 64, 95), fa=(0.55, 0.18), drain=20, regen=9, throttle=0.6),
}


def main():
    for sid, s in SHIPS.items():
        kg = s["t"] * 1000.0
        f = {k: kg * s[k] for k in ("fwd", "rev", "lat", "up", "down")}
        lines = [
            '[gd_resource type="Resource" script_class="ShipStats" load_steps=2 format=3]', "",
            '[ext_resource type="Script" path="res://scripts/ship/ship_stats.gd" id="1_stats"]', "", "[resource]",
            'script = ExtResource("1_stats")', 'display_name = "%s"' % s["name"], "mass_kg = %.1f" % kg,
            "thrust_forward = %.1f" % f["fwd"], "thrust_reverse = %.1f" % f["rev"], "thrust_lateral = %.1f" % f["lat"],
            "thrust_up = %.1f" % f["up"], "thrust_down = %.1f" % f["down"],
            "max_speed_forward = %.1f" % s["v"][0], "max_speed_reverse = %.1f" % s["v"][1],
            "max_speed_lateral = %.1f" % s["v"][2], "max_speed_vertical = %.1f" % s["v"][3], "max_speed_absolute = 700.0",
            "max_rotation_rate_deg = Vector3(%d, %d, %d)" % s["rate"], "rotation_accel_deg = Vector3(%d, %d, %d)" % s["acc"],
            "fa_linear_response = %s" % s["fa"][0], "fa_angular_response = %s" % s["fa"][1],
            "boost_thrust_multiplier = %s" % s["boost_k"], "boost_max_speed = %.1f" % s["boost"], "boost_energy_max = 100.0",
            "boost_drain_per_second = %.1f" % s["drain"], "boost_regen_per_second = %.1f" % s["regen"],
            "boost_regen_delay = 1.5", "boost_min_to_start = 15.0", "throttle_rate = %s" % s["throttle"], ""]
        with open(os.path.join(OUT, sid + "_stats.tres"), "w") as out:
            out.write("\n".join(lines))


if __name__ == "__main__":
    main()
