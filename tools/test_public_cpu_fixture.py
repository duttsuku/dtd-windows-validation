import struct
import unittest

from make_public_cpu_fixture import make_pmx, make_vmd


class CpuFixtureTest(unittest.TestCase):
    def test_mesh_dimensions_and_valid_indices(self):
        for cols in (127, 128, 192):
            data = make_pmx(cols)
            self.assertEqual(data[:17], b"PMX \x00\x00\x00@\x08\x00\x00\x04\x04\x04\x04\x04\x04")
            offset = 17
            for want in ("DTD CPU grid",)*2 + ("DTD-owned CPU fixture",)*2:
                n, = struct.unpack_from("<i", data, offset)
                self.assertEqual(data[offset+4:offset+4+n].decode("utf-16-le"), want)
                offset += 4 + n
            count, = struct.unpack_from("<i", data, offset)
            self.assertEqual(count, cols * 128)
            offset += 4 + count*41
            size, = struct.unpack_from("<i", data, offset)
            self.assertEqual(size, 6*(cols-1)*127)
            inds = struct.unpack_from(f"<{size}i", data, offset+4)
            self.assertEqual((min(inds), max(inds)), (0, count-1))
            self.assertEqual(data[-16:], bytes(16))
            self.assertEqual(data, make_pmx(cols))

    def test_motion(self):
        data = make_vmd()
        self.assertEqual(len(data), 54 + 3*111 + 20)
        self.assertEqual(data[30:50].rstrip(b"\0"), b"DTD CPU grid")
        self.assertEqual(struct.unpack_from("<I", data, 50), (3,))
        frames = []
        for i in range(3):
            offset = 54 + i*111
            self.assertEqual(data[offset:offset+15].rstrip(b"\0"), b"Root")
            frames.append(struct.unpack_from("<If", data, offset+15))
        self.assertEqual(frames, [(0,0), (450,1), (900,2)])


if __name__ == "__main__":
    unittest.main()
