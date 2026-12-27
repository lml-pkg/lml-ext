"""Regenerate the binary64 angular table constants in sampling/sampling_f64.ll."""
from struct import pack
from decimal import Decimal as D, localcontext
from math import comb, factorial
from pathlib import Path
def trig(x, odd):
    term = result = x if odd else D(1)
    for n in range(2 + odd, 90, 2):
        term *= -x * x / (n * (n - 1))
        result += term
    return result


def asin(x):
    if x > D(1) / 8:
        return 2 * asin(x / (2 + 2 * (1 - x * x).sqrt()).sqrt())
    term = result = x
    for n in range(1, 60):
        term *= x * x * (2*n - 1)**2 / ((2*n) * (2*n + 1))
        result += term
    return result


def interpolate(n, lo, hi, fn):
    """Newton interpolation at Chebyshev nodes, converted to ascending powers."""
    pi = 6 * asin(D('0.5'))
    nodes = [(lo + hi + (hi - lo) * trig(pi * (2*k + 1) / (2*n), 0)) / 2 for k in range(n)]
    coeff = []
    for i, x in enumerate(nodes):
        value = fn(x)
        for j in range(i):
            value = (value - coeff[j]) / (x - nodes[j])
        coeff.append(value)
    poly = [coeff[-1]]
    for i in reversed(range(n - 1)):
        poly = ([coeff[i] - nodes[i] * poly[0]] +
                [poly[j-1] - nodes[i] * poly[j] for j in range(1, len(poly))] + [poly[-1]])
    return poly


def split(x):
    return [float(x), float(x - D(float(x)))]


def angle_tables():
    # Approximate (f(x)-x)/x^3 in x^2. Fit intervals chosen by angular
    # sweeps for rounding after conversion to double (not evaluation bounds).
    width = D('0.126')**2
    yield 'sin_tail', [interpolate(5, D(0), D('0.315')**2,
        lambda z: -sum((-z)**k / factorial(2*k + 3) for k in range(24)))]
    yield 'asin_tail', [interpolate(6, D('0.09') * width, width,
        lambda z: sum((z/4)**k * comb(2*k+2, k+1) / (4*(2*k+3)) for k in range(40)))]
    yield 'phases', [split(trig(D(i)/128, 1)) + split(trig(D(i)/128, 0)) for i in range(111)]
    chords = []
    for i in range(32, 248):
        c, h = D(2*i+1)/512, D(1)/512
        # Increase degree as the derivative grows near the branch point.
        degree = 6 + (i >= 128) + (i >= 192) + (i >= 236) + (i >= 244)
        base, *terms = interpolate(degree + 1, -h, h, lambda t: asin(c + t))
        chords.append(split(base) + terms + [0] * (10 - degree))
    yield 'chords', chords


def lit(x):
    return 'f0x' + pack('>d', float(x)).hex().upper()


def main():
    path = Path(__file__).resolve().parents[1] / 'sampling/sampling_f64.ll'
    text = path.read_text()
    rows = []
    for name, data in angle_tables():
        if len(data) == 1:
            # Scalar polynomial coefficients are immediate operands in Horner order.
            assert all(lit(x) in text for x in data[0]), name
            continue
        count = len(data[0])
        row = f'[{count} x double]'
        rows.append(f'@{name} = private unnamed_addr constant [{len(data)} x {row}] [')
        for i, values in enumerate(data):
            values_ir = ', '.join('double ' + lit(x) for x in values)
            comma = ',' if i + 1 < len(data) else ''
            rows.append(f'  {row} [{values_ir}]{comma}')
        rows.append('], align 16\n')
    start = text.index('@phases = private')
    end = text.index('; Arm optimized-routines', start)
    updated = text[:start] + '\n'.join(rows) + '\n' + text[end:]
    if text != updated:
        path.write_text(updated)


if __name__ == '__main__':
    with localcontext() as ctx:
        ctx.prec = 90
        main()
