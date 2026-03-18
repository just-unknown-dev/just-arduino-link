/**
 * @file cobs.h
 * @brief COBS (Consistent Overhead Byte Stuffing) internal header
 *
 * This header provides internal COBS encoding/decoding functions.
 * The public API is exposed through just_arduino_link.h
 */

#ifndef JAL_COBS_H
#define JAL_COBS_H

#include <stdint.h>
#include <stddef.h>
#include "just_arduino_link.h"

namespace jal {
namespace cobs {

/**
 * @brief Maximum COBS overhead byte value.
 *
 * COBS uses overhead bytes in the range [1, 255] to indicate
 * the number of bytes until the next zero (or end of block).
 */
constexpr uint8_t kMaxBlockSize = 254;

/**
 * @brief Calculate worst-case encoded size.
 *
 * COBS adds one overhead byte plus one additional byte for every 254 bytes.
 *
 * @param input_len Length of input data
 * @return Maximum encoded size
 */
inline size_t max_encoded_size(size_t input_len) {
    return input_len + (input_len / kMaxBlockSize) + 1;
}

/**
 * @brief Encode data using COBS algorithm.
 *
 * @param input Input buffer
 * @param input_len Length of input data
 * @param output Output buffer (must have capacity >= max_encoded_size(input_len))
 * @param output_capacity Capacity of output buffer
 * @return Number of bytes written, or negative error code
 */
int32_t encode(
    const uint8_t* input,
    size_t input_len,
    uint8_t* output,
    size_t output_capacity
);

/**
 * @brief Decode COBS-encoded data in-place.
 *
 * In-place decoding is possible because the decoded data is always
 * smaller than or equal to the encoded data.
 *
 * @param buffer Buffer containing encoded data (modified in-place)
 * @param encoded_len Length of encoded data
 * @return Decode result with length and error status
 */
cobs_decode_result_t decode_inplace(uint8_t* buffer, size_t encoded_len);

} // namespace cobs
} // namespace jal

#endif // JAL_COBS_H
