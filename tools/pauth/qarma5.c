// -*- mode:c++ -*-

// Copyright (c) 2020 Metempsy Technology Consulting
// All rights reserved
//
// The license below extends only to copyright in the software and shall
// not be construed as granting a license to any other intellectual
// property including but not limited to intellectual property relating
// to a hardware implementation of the functionality of the software
// licensed hereunder.  You may use the software subject to the license
// terms below provided that you ensure that this notice is replicated
// unmodified and in its entirety in all distributions of the software,
// modified or unmodified, in source code or in binary form.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are
// met: redistributions of source code must retain the above copyright
// notice, this list of conditions and the following disclaimer;
// redistributions in binary form must reproduce the above copyright
// notice, this list of conditions and the following disclaimer in the
// documentation and/or other materials provided with the distribution;
// neither the name of the copyright holders nor the names of its
// contributors may be used to endorse or promote products derived from
// this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
// "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
// LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
// A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
// OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
// SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
// LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
// DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
// THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
// OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

/* QARMA5 adapted from gem5 revision 5fa484e2e02604ad3a5bf01f35ad1f97ca6d17b8. */
#include "pauth.h"

static unsigned cell(uint64_t value, unsigned index)
{
    return (value >> (4 * index)) & 15;
}

static uint64_t permute(uint64_t value, const uint8_t order[16],
                        unsigned rotate, bool inverse)
{
    uint64_t result = 0;
    for (unsigned i = 0; i < 16; ++i) {
        unsigned nibble = cell(value, order[i]);
        if ((rotate >> i) & 1) {
            if (inverse)
                nibble = ((nibble << 1) & 15) | ((nibble ^ (nibble >> 3)) & 1);
            else
                nibble = (nibble >> 1) | (((nibble ^ (nibble >> 1)) & 1) << 3);
        }
        result |= (uint64_t)nibble << (4 * i);
    }
    return result;
}

static uint64_t substitute(uint64_t value, const uint8_t box[16])
{
    uint64_t result = 0;
    for (unsigned i = 0; i < 16; ++i)
        result |= (uint64_t)box[cell(value, i)] << (4 * i);
    return result;
}

static unsigned rol4(unsigned value, unsigned amount)
{
    return ((value << amount) | (value >> (4 - amount))) & 15;
}

static uint64_t mix(uint64_t value)
{
    uint64_t result = 0;
    for (unsigned i = 0; i < 4; ++i) {
        unsigned a = cell(value, i), b = cell(value, i + 4);
        unsigned c = cell(value, i + 8), d = cell(value, i + 12);
        result |= (uint64_t)(rol4(d, 1) ^ rol4(c, 2) ^ rol4(b, 1)) << (4 * i);
        result |= (uint64_t)(rol4(d, 2) ^ rol4(c, 1) ^ rol4(a, 1)) << (4 * (i + 4));
        result |= (uint64_t)(rol4(d, 1) ^ rol4(b, 1) ^ rol4(a, 2)) << (4 * (i + 8));
        result |= (uint64_t)(rol4(c, 1) ^ rol4(b, 2) ^ rol4(a, 1)) << (4 * (i + 12));
    }
    return result;
}

uint64_t pauth_qarma5(uint64_t value, uint64_t tweak, struct pauth_key key)
{
    static const uint64_t rc[] = {
        0, 0x13198a2e03707344, 0xa4093822299f31d0,
        0x082efa98ec4e6c89, 0x452821e638d01377,
    };
    static const uint8_t s[] = {11, 6, 8, 15, 12, 0, 9, 14, 3, 7, 4, 5, 13, 2, 1, 10};
    static const uint8_t si[] = {5, 14, 13, 8, 10, 11, 1, 9, 2, 6, 15, 0, 4, 12, 7, 3};
    static const uint8_t p[] = {13, 6, 11, 0, 7, 12, 1, 10, 8, 3, 14, 5, 2, 9, 4, 15};
    static const uint8_t pi[] = {3, 6, 12, 9, 14, 11, 1, 4, 8, 13, 7, 2, 5, 0, 10, 15};
    static const uint8_t t[] = {4, 5, 6, 7, 11, 2, 3, 8, 12, 13, 14, 15, 0, 1, 10, 9};
    static const uint8_t ti[] = {12, 13, 5, 6, 0, 1, 2, 3, 7, 15, 14, 4, 8, 9, 10, 11};
    const uint64_t alpha = 0xc0ac29b7c97c50dd;
    const uint64_t reflected_key = (key.hi << 63) | ((key.hi >> 1) ^ (key.hi >> 63));
    const unsigned tweak_rotation = 0xd894, inverse_rotation = 0x8f41;

    value ^= key.hi;
    for (unsigned i = 0; i < 5; ++i) {
        value ^= key.lo ^ tweak ^ rc[i];
        if (i)
            value = mix(permute(value, p, 0, false));
        value = substitute(value, s);
        tweak = permute(tweak, t, tweak_rotation, false);
    }
    value ^= reflected_key ^ tweak;
    value = substitute(mix(permute(value, p, 0, false)), s);
    value = mix(permute(value, p, 0, false)) ^ key.lo;
    value = substitute(permute(value, pi, 0, false), si);
    value = permute(mix(value), pi, 0, false) ^ key.hi ^ tweak;
    for (unsigned i = 0; i < 5; ++i) {
        value = substitute(value, si);
        if (i < 4)
            value = permute(mix(value), pi, 0, false);
        tweak = permute(tweak, ti, inverse_rotation, true);
        value ^= tweak ^ key.lo ^ rc[4 - i] ^ alpha;
    }
    return value ^ reflected_key;
}
