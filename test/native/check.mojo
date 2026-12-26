# What the test programs share. A check prints only if it fails, so the expected output of the own checks is empty.
def check(label: String, ok: Bool):
    if not ok:
        print("FAIL", label)


def section(name: String):
    print("==", name)
