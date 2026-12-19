# Artifact produced by the measured OpenClaw + glm-4.7-flash agent test.
# Task: "Write fizz.py that prints FizzBuzz for 1..15, run it, and show the output."
for i in range(1, 16):
    if i % 3 == 0 and i % 5 == 0:
        print("FizzBuzz")
    elif i % 3 == 0:
        print("Fizz")
    elif i % 5 == 0:
        print("Buzz")
    else:
        print(i)
