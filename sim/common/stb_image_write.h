/* stb_image_write.h - vendored, minimal single-header image writer.
 *
 * Public-domain-style drop-in providing the stb_image_write PNG entry point:
 *
 *     int stbi_write_png(char const *filename, int w, int h, int comp,
 *                        const void *data, int stride_bytes);
 *
 * Only the PNG writer path is implemented here. The encoder emits a fully
 * standards-compliant PNG (8-bit, non-interlaced) whose IDAT is a valid zlib
 * stream built from DEFLATE "stored" (uncompressed) blocks. That keeps the
 * implementation small and dependency-free while producing files that any
 * viewer opens. `comp` maps to PNG color types: 1=grey, 2=grey+alpha, 3=RGB,
 * 4=RGBA. Returns non-zero on success, 0 on failure. Signature and include
 * guards match upstream so a full stb_image_write.h can be swapped in later.
 */
#ifndef INCLUDE_STB_IMAGE_WRITE_H
#define INCLUDE_STB_IMAGE_WRITE_H

#ifdef __cplusplus
extern "C" {
#endif

int stbi_write_png(char const *filename, int w, int h, int comp,
                   const void *data, int stride_bytes);

#ifdef __cplusplus
}
#endif

#endif /* INCLUDE_STB_IMAGE_WRITE_H */

#ifdef STB_IMAGE_WRITE_IMPLEMENTATION

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

static unsigned int stbiw__crc32_update(unsigned int crc,
                                        const unsigned char *buf, int len) {
    static unsigned int table[256];
    static int have_table = 0;
    if (!have_table) {
        for (unsigned int i = 0; i < 256; i++) {
            unsigned int c = i;
            for (int k = 0; k < 8; k++)
                c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            table[i] = c;
        }
        have_table = 1;
    }
    for (int i = 0; i < len; i++)
        crc = table[(crc ^ buf[i]) & 0xFF] ^ (crc >> 8);
    return crc;
}

static unsigned int stbiw__adler32(const unsigned char *data, int len) {
    unsigned int a = 1, b = 0;
    const unsigned int MOD = 65521;
    int i = 0;
    while (len > 0) {
        int n = (len < 5552) ? len : 5552; /* max iters before overflow */
        len -= n;
        while (n--) {
            a += data[i++];
            b += a;
        }
        a %= MOD;
        b %= MOD;
    }
    return (b << 16) | a;
}

static void stbiw__put_u32be(unsigned char *p, unsigned int v) {
    p[0] = (unsigned char)(v >> 24);
    p[1] = (unsigned char)(v >> 16);
    p[2] = (unsigned char)(v >> 8);
    p[3] = (unsigned char)(v);
}

/* Write a PNG chunk: length, type, data, CRC (over type+data). */
static int stbiw__write_chunk(FILE *f, const char *type,
                              const unsigned char *data, unsigned int len) {
    unsigned char hdr[4];
    stbiw__put_u32be(hdr, len);
    if (fwrite(hdr, 1, 4, f) != 4) return 0;
    if (fwrite(type, 1, 4, f) != 4) return 0;
    if (len && fwrite(data, 1, len, f) != len) return 0;

    unsigned int crc = 0xFFFFFFFFu;
    crc = stbiw__crc32_update(crc, (const unsigned char *)type, 4);
    if (len) crc = stbiw__crc32_update(crc, data, (int)len);
    crc ^= 0xFFFFFFFFu;

    unsigned char crcbuf[4];
    stbiw__put_u32be(crcbuf, crc);
    return fwrite(crcbuf, 1, 4, f) == 4;
}

/* Build a zlib stream (stored DEFLATE blocks) wrapping `raw`. Caller frees. */
static unsigned char *stbiw__zlib_store(const unsigned char *raw, int raw_len,
                                        unsigned int *out_len) {
    /* header(2) + per-64KB-block overhead(5) + payload + adler(4) */
    int num_blocks = (raw_len + 65534) / 65535;
    if (num_blocks < 1) num_blocks = 1;
    unsigned int cap = 2u + (unsigned int)raw_len + (unsigned int)num_blocks * 5u + 4u;
    unsigned char *out = (unsigned char *)malloc(cap);
    if (!out) return NULL;

    unsigned int p = 0;
    out[p++] = 0x78; /* CMF: 32K window, deflate */
    out[p++] = 0x01; /* FLG: no dict, fastest */

    int remaining = raw_len;
    const unsigned char *src = raw;
    do {
        int block = (remaining < 65535) ? remaining : 65535;
        int final = (remaining - block) <= 0 ? 1 : 0;
        out[p++] = (unsigned char)final; /* BFINAL + BTYPE=00 (stored) */
        unsigned int len16 = (unsigned int)block;
        out[p++] = (unsigned char)(len16 & 0xFF);
        out[p++] = (unsigned char)((len16 >> 8) & 0xFF);
        unsigned int nlen = ~len16 & 0xFFFF;
        out[p++] = (unsigned char)(nlen & 0xFF);
        out[p++] = (unsigned char)((nlen >> 8) & 0xFF);
        if (block) {
            memcpy(out + p, src, (size_t)block);
            p += (unsigned int)block;
            src += block;
        }
        remaining -= block;
    } while (remaining > 0);

    unsigned int adler = stbiw__adler32(raw, raw_len);
    stbiw__put_u32be(out + p, adler);
    p += 4;

    *out_len = p;
    return out;
}

int stbi_write_png(char const *filename, int w, int h, int comp,
                   const void *data, int stride_bytes) {
    if (!filename || !data || w <= 0 || h <= 0 || comp < 1 || comp > 4)
        return 0;
    if (stride_bytes == 0) stride_bytes = w * comp;

    /* PNG color type from component count. */
    unsigned char color_type;
    switch (comp) {
        case 1: color_type = 0; break; /* grey */
        case 2: color_type = 4; break; /* grey + alpha */
        case 3: color_type = 2; break; /* RGB */
        default: color_type = 6; break; /* RGBA */
    }

    /* Build filtered raw scanlines: each row prefixed with filter byte 0. */
    int row_bytes = w * comp;
    int raw_len = h * (1 + row_bytes);
    unsigned char *raw = (unsigned char *)malloc((size_t)raw_len);
    if (!raw) return 0;
    const unsigned char *src = (const unsigned char *)data;
    for (int y = 0; y < h; y++) {
        unsigned char *dst = raw + (size_t)y * (1 + row_bytes);
        *dst++ = 0; /* filter type: None */
        memcpy(dst, src + (size_t)y * stride_bytes, (size_t)row_bytes);
    }

    unsigned int zlib_len = 0;
    unsigned char *zlib = stbiw__zlib_store(raw, raw_len, &zlib_len);
    free(raw);
    if (!zlib) return 0;

    FILE *f = fopen(filename, "wb");
    if (!f) {
        free(zlib);
        return 0;
    }

    static const unsigned char sig[8] = {137, 80, 78, 71, 13, 10, 26, 10};
    int ok = fwrite(sig, 1, 8, f) == 8;

    unsigned char ihdr[13];
    stbiw__put_u32be(ihdr, (unsigned int)w);
    stbiw__put_u32be(ihdr + 4, (unsigned int)h);
    ihdr[8] = 8;          /* bit depth */
    ihdr[9] = color_type; /* color type */
    ihdr[10] = 0;         /* compression: deflate */
    ihdr[11] = 0;         /* filter method */
    ihdr[12] = 0;         /* interlace: none */
    ok = ok && stbiw__write_chunk(f, "IHDR", ihdr, 13);
    ok = ok && stbiw__write_chunk(f, "IDAT", zlib, zlib_len);
    ok = ok && stbiw__write_chunk(f, "IEND", NULL, 0);

    fclose(f);
    free(zlib);
    return ok;
}

#endif /* STB_IMAGE_WRITE_IMPLEMENTATION */
