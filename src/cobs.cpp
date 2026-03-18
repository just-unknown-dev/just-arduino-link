/**
 * @file cobs.cpp
 * @brief COBS (Consistent Overhead Byte Stuffing) implementation
 *
 * Implements Consistent Overhead Byte Stuffing algorithm for
 * packet framing over serial connections. COBS guarantees:
 * - No zero bytes in encoded output (allowing 0x00 as delimiter)
 * - Predictable overhead (at most 1 byte per 254 input bytes + 1)
 * - In-place decoding capability
 *
 * COBS encoding reference:
 *   https://en.wikipedia.org/wiki/Consistent_Overhead_Byte_Stuffing
 *
 * Each encoded block consists of:
 *   [code] [data_1] [data_2] ... [data_(code-1)]
 *
 * Where:
 *   - code = 0x01: No data bytes follow, original had a zero here
 *   - code = 0x02-0xFE: (code-1) data bytes follow, original had a zero after
 *   - code = 0xFF: 254 data bytes follow, no implicit trailing zero
 */

#include "cobs.h"
#include <cstring>

namespace jal {
namespace cobs {

int32_t encode(
    const uint8_t* input,
    size_t input_len,
    uint8_t* output,
    size_t output_capacity
) {
    // Validate parameters
    if (input == nullptr && input_len > 0) {
        return static_cast<int32_t>(JAL_ERR_NULL_PTR);
    }
    if (output == nullptr) {
        return static_cast<int32_t>(JAL_ERR_NULL_PTR);
    }

    const size_t max_size = max_encoded_size(input_len);
    if (output_capacity < max_size) {
        return static_cast<int32_t>(JAL_ERR_BUFFER_OVERFLOW);
    }

    // Handle empty input: encoded as single byte 0x01
    if (input_len == 0) {
        output[0] = 0x01;
        return 1;
    }

    size_t read_idx = 0;
    size_t write_idx = 1;  // Reserve first byte for initial code
    size_t code_idx = 0;   // Position of current code byte
    uint8_t code = 0x01;   // Code starts at 1 (will become distance to next zero or end)

    while (read_idx < input_len) {
        if (input[read_idx] == 0x00) {
            // Zero byte found: write code at code_idx, start new block
            output[code_idx] = code;
            code_idx = write_idx++;
            code = 0x01;
            read_idx++;
        } else {
            // Non-zero byte: copy to output
            output[write_idx++] = input[read_idx++];
            code++;

            // Block full (254 data bytes): write code 0xFF, start new block
            if (code == 0xFF) {
                output[code_idx] = code;
                code_idx = write_idx++;
                code = 0x01;
            }
        }
    }

    // Write final code byte (distance to end of data + 1)
    output[code_idx] = code;

    return static_cast<int32_t>(write_idx);
}

cobs_decode_result_t decode_inplace(uint8_t* buffer, size_t encoded_len) {
    cobs_decode_result_t result = {0, JAL_OK};

    // Validate parameters
    if (buffer == nullptr && encoded_len > 0) {
        result.error = JAL_ERR_NULL_PTR;
        return result;
    }

    // Handle empty input
    if (encoded_len == 0) {
        result.decoded_len = 0;
        return result;
    }

    size_t read_idx = 0;
    size_t write_idx = 0;

    while (read_idx < encoded_len) {
        uint8_t code = buffer[read_idx];

        // Code of 0x00 is the packet delimiter - stop decoding
        if (code == 0x00) {
            break;
        }

        read_idx++;  // Move past code byte

        // Validate: we need (code - 1) data bytes available
        if (read_idx + (code - 1) > encoded_len) {
            result.error = JAL_ERR_INVALID_ENCODING;
            return result;
        }

        // Copy (code - 1) data bytes
        // Using memmove for in-place safety (though regions shouldn't overlap in practice)
        for (size_t i = 0; i < static_cast<size_t>(code - 1); i++) {
            buffer[write_idx++] = buffer[read_idx++];
        }

        // If code < 0xFF, the original data had a zero byte here
        // BUT only if we haven't reached the end of the encoded data
        if (code < 0xFF && read_idx < encoded_len && buffer[read_idx] != 0x00) {
            buffer[write_idx++] = 0x00;
        }
    }

    result.decoded_len = write_idx;
    return result;
}

} // namespace cobs
} // namespace jal

// =============================================================================
// C API implementations (extern "C" wrappers)
// =============================================================================

extern "C" {

JAL_EXPORT size_t jal_cobs_max_encoded_size(size_t input_len) {
    return jal::cobs::max_encoded_size(input_len);
}

JAL_EXPORT int32_t jal_cobs_encode(
    const uint8_t* input,
    size_t input_len,
    uint8_t* output,
    size_t output_capacity
) {
    return jal::cobs::encode(input, input_len, output, output_capacity);
}

JAL_EXPORT cobs_decode_result_t jal_cobs_decode_inplace(
    uint8_t* buffer,
    size_t encoded_len
) {
    return jal::cobs::decode_inplace(buffer, encoded_len);
}

} // extern "C"
