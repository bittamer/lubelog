# Rebuild vehicle distance from readings and never store it

A replacement or a rollover is a property of the first reading after it: what happened, and where the odometer stopped before. The old odometer's last reading may stay unknown. Vehicle distance is computed from all readings whenever it is needed, on the device and on the server. A backdated reading or a late replacement therefore corrects everything after it, no stored total can go stale, and readings that arrive in any order give the same result. The cost is reading a vehicle's whole reading history, which is short.

Any offset between the odometer and the vehicle's distance follows from the two readings around a change. It is not entered or stored on its own, because it could then contradict them.

Owners make mistakes, and a device may have confirmed a reading offline before anybody could compare it. Contradictions are therefore saved and flagged, never refused. One reading that alone contradicts its neighbours is set aside. Any other drop leaves an unknown distance in between. Where both explanations fit, the smaller distance counts, so the total is a minimum and is labelled as one. The alternative was to guess a replacement or to add negative trips. Either would turn a typing error into distance nobody drove.
