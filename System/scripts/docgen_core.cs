// Native .NET Framework helpers for System/scripts/docgen.ps1 (compiled with Add-Type).
// C# 5 compatible (Windows PowerShell 5.1 CodeDom compiler); no external dependencies.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Text;

public static class DocgenZip
{
    public static Dictionary<string, byte[]> ReadAll(string path)
    {
        var result = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (var zip = new ZipArchive(fs, ZipArchiveMode.Read))
        {
            foreach (var entry in zip.Entries)
            {
                if (entry.FullName.EndsWith("/")) continue;
                using (var ms = new MemoryStream())
                {
                    using (var s = entry.Open()) s.CopyTo(ms);
                    result[entry.FullName] = ms.ToArray();
                }
            }
        }
        return result;
    }

    public static void Write(string path, Dictionary<string, byte[]> entries)
    {
        string full = Path.GetFullPath(path);
        string dir = Path.GetDirectoryName(full);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        string tmp = full + ".tmp";
        if (File.Exists(tmp)) File.Delete(tmp);
        var names = new List<string>(entries.Keys);
        names.Sort(StringComparer.Ordinal);
        using (var fs = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write))
        using (var zip = new ZipArchive(fs, ZipArchiveMode.Create))
        {
            foreach (var name in names)
            {
                var e = zip.CreateEntry(name, CompressionLevel.Optimal);
                e.LastWriteTime = new DateTimeOffset(1980, 1, 1, 0, 0, 0, TimeSpan.Zero);
                using (var s = e.Open())
                {
                    byte[] data = entries[name];
                    s.Write(data, 0, data.Length);
                }
            }
        }
        if (File.Exists(full)) File.Delete(full);
        File.Move(tmp, full);
    }
}

public static class DocgenImage
{
    private static int BE16(byte[] b, int i) { return (b[i] << 8) | b[i + 1]; }
    private static int LE16(byte[] b, int i) { return b[i] | (b[i + 1] << 8); }
    private static int BE32(byte[] b, int i) { return (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]; }
    private static int LE32(byte[] b, int i) { return b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24); }

    // Returns {width, height} or {0, 0} when unreadable.
    public static int[] Size(string path)
    {
        byte[] d;
        try { d = File.ReadAllBytes(path); } catch { return new int[] { 0, 0 }; }
        try
        {
            if (d.Length >= 24 && d[0] == 0x89 && d[1] == 0x50 && d[2] == 0x4E && d[3] == 0x47)
                return new int[] { BE32(d, 16), BE32(d, 20) };
            if (d.Length >= 10 && d[0] == (byte)'G' && d[1] == (byte)'I' && d[2] == (byte)'F')
                return new int[] { LE16(d, 6), LE16(d, 8) };
            if (d.Length >= 26 && d[0] == (byte)'B' && d[1] == (byte)'M')
            {
                int h = LE32(d, 22);
                if (h < 0) h = -h;
                return new int[] { LE32(d, 18), h };
            }
            if (d.Length >= 4 && d[0] == 0xFF && d[1] == 0xD8)
            {
                int pos = 2;
                while (pos + 4 <= d.Length)
                {
                    if (d[pos] != 0xFF) { pos++; continue; }
                    int marker = d[pos + 1];
                    pos += 2;
                    if (marker == 0xD8 || marker == 0xD9 || (marker >= 0xD0 && marker <= 0xD7)) continue;
                    if (pos + 2 > d.Length) break;
                    int seglen = BE16(d, pos);
                    if ((marker >= 0xC0 && marker <= 0xC3) || (marker >= 0xC5 && marker <= 0xC7) ||
                        (marker >= 0xC9 && marker <= 0xCB) || (marker >= 0xCD && marker <= 0xCF))
                    {
                        if (pos + 7 <= d.Length) return new int[] { BE16(d, pos + 5), BE16(d, pos + 3) };
                        break;
                    }
                    pos += seglen;
                }
            }
        }
        catch { }
        return new int[] { 0, 0 };
    }
}

public class DocgenPngData
{
    public int Width;
    public int Height;
    public byte[] Rgb;
}

public class DocgenCompareResult
{
    public bool Ok;
    public string Error;
    public int Width;
    public int Height;
    public long ComparedPixels;
    public long MaskedPixels;
    public double MeanDiff;
    public double ChangedFraction;
    public string DiffImage;

    public DocgenCompareResult()
    {
        Ok = false;
        Error = "";
        DiffImage = "";
    }
}

public static class DocgenPng
{
    private static uint BE32(byte[] b, int i)
    {
        return ((uint)b[i] << 24) | ((uint)b[i + 1] << 16) | ((uint)b[i + 2] << 8) | (uint)b[i + 3];
    }

    private static void PutBE32(MemoryStream ms, uint v)
    {
        ms.WriteByte((byte)((v >> 24) & 255));
        ms.WriteByte((byte)((v >> 16) & 255));
        ms.WriteByte((byte)((v >> 8) & 255));
        ms.WriteByte((byte)(v & 255));
    }

    private static byte[] Inflate(byte[] data, int offset, int count)
    {
        using (var input = new MemoryStream(data, offset, count, false))
        using (var ds = new DeflateStream(input, CompressionMode.Decompress))
        using (var output = new MemoryStream())
        {
            byte[] buf = new byte[65536];
            int n;
            while ((n = ds.Read(buf, 0, buf.Length)) > 0) output.Write(buf, 0, n);
            return output.ToArray();
        }
    }

    private static byte[] Deflate(byte[] data)
    {
        using (var output = new MemoryStream())
        {
            using (var ds = new DeflateStream(output, CompressionMode.Compress, true))
            {
                ds.Write(data, 0, data.Length);
            }
            return output.ToArray();
        }
    }

    private static uint Adler32(byte[] data)
    {
        uint a = 1, b = 0;
        for (int i = 0; i < data.Length; i++)
        {
            a = (a + data[i]) % 65521;
            b = (b + a) % 65521;
        }
        return (b << 16) | a;
    }

    private static uint[] crcTable;

    private static uint Crc32(byte[] data, int offset, int count)
    {
        if (crcTable == null)
        {
            uint[] table = new uint[256];
            for (uint n = 0; n < 256; n++)
            {
                uint c = n;
                for (int k = 0; k < 8; k++)
                {
                    if ((c & 1) != 0) c = 0xEDB88320u ^ (c >> 1);
                    else c = c >> 1;
                }
                table[n] = c;
            }
            crcTable = table;
        }
        uint crc = 0xFFFFFFFFu;
        for (int i = offset; i < offset + count; i++)
            crc = crcTable[(crc ^ data[i]) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFFu;
    }

    private static int Paeth(int a, int b, int c)
    {
        int p = a + b - c;
        int pa = Math.Abs(p - a), pb = Math.Abs(p - b), pc = Math.Abs(p - c);
        if (pa <= pb && pa <= pc) return a;
        if (pb <= pc) return b;
        return c;
    }

    public static DocgenPngData ReadRgb(string path)
    {
        byte[] data = File.ReadAllBytes(path);
        if (data.Length < 8 || data[0] != 0x89 || data[1] != 0x50 || data[2] != 0x4E || data[3] != 0x47)
            throw new Exception("not a PNG: " + path);
        int pos = 8;
        int w = 0, h = 0, bitDepth = 0, colorType = -1, interlace = 0;
        byte[] palette = null;
        var idat = new MemoryStream();
        while (pos + 8 <= data.Length)
        {
            int length = (int)BE32(data, pos);
            string type = Encoding.ASCII.GetString(data, pos + 4, 4);
            int dstart = pos + 8;
            if (dstart + length > data.Length) break;
            if (type == "IHDR")
            {
                w = (int)BE32(data, dstart);
                h = (int)BE32(data, dstart + 4);
                bitDepth = data[dstart + 8];
                colorType = data[dstart + 9];
                interlace = data[dstart + 12];
            }
            else if (type == "PLTE") palette = Slice(data, dstart, length);
            else if (type == "IDAT") idat.Write(data, dstart, length);
            else if (type == "IEND") break;
            pos = dstart + length + 4;
        }
        if (bitDepth != 8 || interlace != 0) throw new Exception("unsupported PNG format (need 8-bit non-interlaced): " + path);
        int channels;
        if (colorType == 0) channels = 1;
        else if (colorType == 2) channels = 3;
        else if (colorType == 3) channels = 1;
        else if (colorType == 4) channels = 2;
        else if (colorType == 6) channels = 4;
        else throw new Exception("unsupported PNG color type " + colorType + ": " + path);
        byte[] z = idat.ToArray();
        if (z.Length < 6) throw new Exception("invalid PNG IDAT: " + path);
        byte[] raw = Inflate(z, 2, z.Length - 6);
        int stride = w * channels;
        if (raw.Length < (long)(stride + 1) * h) throw new Exception("truncated PNG data: " + path);
        byte[] prev = new byte[stride];
        byte[] line = new byte[stride];
        byte[] rgb = new byte[w * h * 3];
        int rp = 0;
        for (int y = 0; y < h; y++)
        {
            int ft = raw[rp++];
            Buffer.BlockCopy(raw, rp, line, 0, stride);
            rp += stride;
            if (ft == 1)
            {
                for (int i = channels; i < stride; i++) line[i] = (byte)(line[i] + line[i - channels]);
            }
            else if (ft == 2)
            {
                for (int i = 0; i < stride; i++) line[i] = (byte)(line[i] + prev[i]);
            }
            else if (ft == 3)
            {
                for (int i = 0; i < stride; i++)
                {
                    int left = i >= channels ? line[i - channels] : 0;
                    line[i] = (byte)(line[i] + ((left + prev[i]) >> 1));
                }
            }
            else if (ft == 4)
            {
                for (int i = 0; i < stride; i++)
                {
                    int left = i >= channels ? line[i - channels] : 0;
                    int upleft = i >= channels ? prev[i - channels] : 0;
                    line[i] = (byte)(line[i] + Paeth(left, prev[i], upleft));
                }
            }
            else if (ft != 0) throw new Exception("unknown PNG filter " + ft + ": " + path);
            int baseIdx = y * w * 3;
            if (colorType == 2)
            {
                Buffer.BlockCopy(line, 0, rgb, baseIdx, w * 3);
            }
            else if (colorType == 6)
            {
                for (int x = 0; x < w; x++)
                {
                    rgb[baseIdx + x * 3] = line[x * 4];
                    rgb[baseIdx + x * 3 + 1] = line[x * 4 + 1];
                    rgb[baseIdx + x * 3 + 2] = line[x * 4 + 2];
                }
            }
            else if (colorType == 0 || colorType == 4)
            {
                int step = colorType == 4 ? 2 : 1;
                for (int x = 0; x < w; x++)
                {
                    byte g = line[x * step];
                    rgb[baseIdx + x * 3] = g;
                    rgb[baseIdx + x * 3 + 1] = g;
                    rgb[baseIdx + x * 3 + 2] = g;
                }
            }
            else if (colorType == 3)
            {
                if (palette == null) throw new Exception("palette PNG without PLTE: " + path);
                for (int x = 0; x < w; x++)
                {
                    int p = line[x] * 3;
                    if (p + 2 < palette.Length)
                    {
                        rgb[baseIdx + x * 3] = palette[p];
                        rgb[baseIdx + x * 3 + 1] = palette[p + 1];
                        rgb[baseIdx + x * 3 + 2] = palette[p + 2];
                    }
                }
            }
            byte[] swap = prev; prev = line; line = swap;
        }
        var img = new DocgenPngData();
        img.Width = w; img.Height = h; img.Rgb = rgb;
        return img;
    }

    private static byte[] Slice(byte[] data, int offset, int count)
    {
        byte[] b = new byte[count];
        Buffer.BlockCopy(data, offset, b, 0, count);
        return b;
    }

    private static void WriteChunk(MemoryStream ms, string type, byte[] data)
    {
        PutBE32(ms, (uint)data.Length);
        byte[] t = Encoding.ASCII.GetBytes(type);
        ms.Write(t, 0, 4);
        ms.Write(data, 0, data.Length);
        byte[] crcInput = new byte[4 + data.Length];
        Buffer.BlockCopy(t, 0, crcInput, 0, 4);
        Buffer.BlockCopy(data, 0, crcInput, 4, data.Length);
        PutBE32(ms, Crc32(crcInput, 0, crcInput.Length));
    }

    public static void WriteRgb(string path, int w, int h, byte[] rgb)
    {
        int stride = w * 3;
        byte[] raw = new byte[(stride + 1) * h];
        int p = 0;
        for (int y = 0; y < h; y++)
        {
            raw[p++] = 0;
            Buffer.BlockCopy(rgb, y * stride, raw, p, stride);
            p += stride;
        }
        byte[] deflated = Deflate(raw);
        byte[] z = new byte[2 + deflated.Length + 4];
        z[0] = 0x78; z[1] = 0x9C;
        Buffer.BlockCopy(deflated, 0, z, 2, deflated.Length);
        uint adler = Adler32(raw);
        int ap = 2 + deflated.Length;
        z[ap] = (byte)((adler >> 24) & 255);
        z[ap + 1] = (byte)((adler >> 16) & 255);
        z[ap + 2] = (byte)((adler >> 8) & 255);
        z[ap + 3] = (byte)(adler & 255);
        byte[] ihdr = new byte[13];
        ihdr[0] = (byte)((w >> 24) & 255); ihdr[1] = (byte)((w >> 16) & 255); ihdr[2] = (byte)((w >> 8) & 255); ihdr[3] = (byte)(w & 255);
        ihdr[4] = (byte)((h >> 24) & 255); ihdr[5] = (byte)((h >> 16) & 255); ihdr[6] = (byte)((h >> 8) & 255); ihdr[7] = (byte)(h & 255);
        ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
        using (var ms = new MemoryStream())
        {
            byte[] sig = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
            ms.Write(sig, 0, 8);
            WriteChunk(ms, "IHDR", ihdr);
            WriteChunk(ms, "IDAT", z);
            WriteChunk(ms, "IEND", new byte[0]);
            string dir = Path.GetDirectoryName(Path.GetFullPath(path));
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            File.WriteAllBytes(path, ms.ToArray());
        }
    }

    public static DocgenCompareResult Compare(string exPath, string outPath, int[] masks, string diffPath,
        int pixelThreshold, double maxMeanDiff, double maxChangedFraction)
    {
        var res = new DocgenCompareResult();
        res.DiffImage = Path.GetFileName(diffPath);
        DocgenPngData a = ReadRgb(exPath);
        DocgenPngData b = ReadRgb(outPath);
        res.Width = a.Width; res.Height = a.Height;
        if (a.Width != b.Width || a.Height != b.Height)
        {
            res.Error = "render size differs: " + a.Width + "x" + a.Height + " vs " + b.Width + "x" + b.Height;
            return res;
        }
        int ew = a.Width, eh = a.Height;
        byte[] mask = new byte[ew * eh];
        if (masks != null)
        {
            for (int k = 0; k + 3 < masks.Length; k += 4)
            {
                int x0 = Math.Max(0, Math.Min(ew, masks[k]));
                int y0 = Math.Max(0, Math.Min(eh, masks[k + 1]));
                int x1 = Math.Max(0, Math.Min(ew, masks[k + 2]));
                int y1 = Math.Max(0, Math.Min(eh, masks[k + 3]));
                if (x1 <= x0 || y1 <= y0) continue;
                byte[] ones = new byte[x1 - x0];
                for (int z = 0; z < ones.Length; z++) ones[z] = 1;
                for (int yy = y0; yy < y1; yy++) Buffer.BlockCopy(ones, 0, mask, yy * ew + x0, ones.Length);
            }
        }
        byte[] ex = a.Rgb, ou = b.Rgb;
        byte[] diff = new byte[ew * eh * 3];
        long compared = 0, changed = 0, masked = 0, totalAbs = 0;
        for (int idx = 0; idx < ew * eh; idx++)
        {
            int p = idx * 3;
            if (mask[idx] != 0)
            {
                masked++;
                diff[p] = 35; diff[p + 1] = 35; diff[p + 2] = 90;
                continue;
            }
            int er = ex[p], eg = ex[p + 1], eb = ex[p + 2];
            int orr = ou[p], og = ou[p + 1], ob = ou[p + 2];
            int dr = er - orr; if (dr < 0) dr = -dr;
            int dg = eg - og; if (dg < 0) dg = -dg;
            int db = eb - ob; if (db < 0) db = -db;
            compared++;
            totalAbs += dr + dg + db;
            if (dr > pixelThreshold || dg > pixelThreshold || db > pixelThreshold)
            {
                changed++;
                diff[p] = 255; diff[p + 1] = 0; diff[p + 2] = 0;
            }
            else
            {
                int gray = (er * 3 + eg * 6 + eb) / 10;
                int dim = gray / 2;
                diff[p] = (byte)dim; diff[p + 1] = (byte)dim; diff[p + 2] = (byte)dim;
            }
        }
        WriteRgb(diffPath, ew, eh, diff);
        res.ComparedPixels = compared;
        res.MaskedPixels = masked;
        res.MeanDiff = compared > 0 ? (double)totalAbs / (double)(compared * 3 * 255) : 0.0;
        res.ChangedFraction = compared > 0 ? (double)changed / (double)compared : 0.0;
        res.Ok = res.MeanDiff <= maxMeanDiff && res.ChangedFraction <= maxChangedFraction;
        return res;
    }
}
