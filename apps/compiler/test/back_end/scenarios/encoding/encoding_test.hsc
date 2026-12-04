/*
 * std/encoding's base64 and hex: RFC 4648's test vectors both ways, the URL alphabet and unpadded text, and the text
 * decoding refuses. JSON is in json_test.hsc.
 */
package encoding_test

import base64 from "std:encoding/base64"
import hex from "std:encoding/hex"
import testing from "std:testing"

/** Encode a string's bytes as base64 into buffer, giving the text, or "" when it doesn't fit. */
encoded :: fn(data : string, buffer : mut u8[], alphabet := base64.Alphabet.Standard, padded := true) -> string {
    count :: base64.encode(string_bytes(data), buffer, alphabet, padded) or_return ""
    if count > buffer.count {
        return ""
    }
    return string_of_bytes(buffer[0..<count])
}

/** Decode base64 text into buffer, giving the bytes as a string, or null when it isn't base64. */
decoded :: fn(text : string, buffer : mut u8[], alphabet := base64.Alphabet.Standard, padded := true) -> string? {
    count :: base64.decode(string_bytes(text), buffer, alphabet, padded) or_return null
    if count > buffer.count {
        return null
    }
    return string_of_bytes(buffer[0..<count])
}

encodes_rfc_4648_vectors #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[64]
    plain :: string.["", "f", "fo", "foo", "foob", "fooba", "foobar"]
    padded :: string.["", "Zg==", "Zm8=", "Zm9v", "Zm9vYg==", "Zm9vYmE=", "Zm9vYmFy"]
    unpadded :: string.["", "Zg", "Zm8", "Zm9v", "Zm9vYg", "Zm9vYmE", "Zm9vYmFy"]
    for text, i in plain {
        if i < padded.count && i < unpadded.count {
            testing.expect_eq(t, encoded(text, buffer[0..<64]), padded[i], "padded")
            testing.expect_eq(t, encoded(text, buffer[0..<64], padded = false), unpadded[i], "unpadded")
            testing.expect_eq(t, base64.encoded_count(text.count), padded[i].count, "its padded length")
            testing.expect_eq(t, base64.encoded_count(text.count, false), unpadded[i].count, "its unpadded length")
            testing.expect_eq(t, decoded(padded[i], buffer[0..<64]), text, "decoded padded")
            testing.expect_eq(t, decoded(unpadded[i], buffer[0..<64], padded = false), text, "decoded unpadded")
            testing.expect_ge(t, base64.decoded_most(unpadded[i].count), text.count, "room enough for it")
        }
    }
    return .Ok
}

uses_the_url_alphabet #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[16]
    // 0xfb 0xff 0xbf: every place 62 or 63
    raw :: u8.[0xfb, 0xff, 0xbf]
    data :: string_of_bytes(raw[0..<3])
    testing.expect_eq(t, encoded(data, buffer[0..<16]), "+/+/", "standard")
    testing.expect_eq(t, encoded(data, buffer[0..<16], .Url), "-_-_", "url")
    testing.expect_eq(t, decoded("-_-_", buffer[0..<16], .Url), data, "decoded url")
    testing.expect_none(t, decoded("-_-_", buffer[0..<16]), "not standard")
    testing.expect_none(t, decoded("+/+/", buffer[0..<16], .Url), "nor standard url")
    return .Ok
}

refuses_what_isnt_base64 #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[16]
    testing.expect_eq(t, decoded("Zm9v\r\n YmFy", buffer[0..<16]), "foobar", "whitespace skipped")
    testing.expect_none(t, decoded("Zm9", buffer[0..<16]), "a padded text's group cut short")
    testing.expect_none(t, decoded("Z", buffer[0..<16], padded = false), "a single character left over")
    testing.expect_none(t, decoded("Zg==", buffer[0..<16], padded = false), "padding where there's none")
    testing.expect_none(t, decoded("Zh==", buffer[0..<16]), "bits left over that aren't 0")
    testing.expect_none(t, decoded("Zm8==", buffer[0..<16]), "too much padding")
    testing.expect_none(t, decoded("Z===", buffer[0..<16]), "padding too soon")
    testing.expect_none(t, decoded("Zg==Zg==", buffer[0..<16]), "a group after padding")
    testing.expect_none(t, decoded("Zm9v!", buffer[0..<16]), "another character")
    testing.expect_none(t, decoded("Zm9vYmFy", buffer[0..<5]), "too little room")
    testing.expect_eq(t, encoded("foobar", buffer[0..<7]), "", "nor to encode")
    return .Ok
}

encodes_hex #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[16]
    count :: testing.require_some(t, hex.encode(string_bytes("foobar"), buffer[0..<16]), "room")?
    testing.require_eq(t, count, 12, "two digits a byte")?
    testing.expect_eq(t, string_of_bytes(buffer[0..<12]), "666f6f626172", "RFC 4648's vector")
    data :: u8.[0x00, 0xab, 0xff]
    upper :: testing.require_some(t, hex.encode(data[0..<3], buffer[0..<16], true), "room")?
    testing.require_eq(t, upper, 6, "uppercase")?
    testing.expect_eq(t, string_of_bytes(buffer[0..<6]), "00ABFF", "uppercase digits")
    testing.expect_none(t, hex.encode(data[0..<3], buffer[0..<5]), "too little room")
    bytes : u8[8]
    testing.expect_eq(t, hex.decode(string_bytes("00aBfF"), bytes[0..<8]), 3, "either case")
    testing.expect_eq(t, bytes[1], 0xab, "the middle byte")
    testing.expect_eq(t, bytes[2], 0xff, "and the last")
    testing.expect_none(t, hex.decode(string_bytes("abc"), bytes[0..<8]), "an odd count")
    testing.expect_none(t, hex.decode(string_bytes("0g"), bytes[0..<8]), "not a digit")
    testing.expect_none(t, hex.decode(string_bytes("0011"), bytes[0..<1]), "too little room")
    testing.expect_eq(t, hex.digit_value(cast[u8]('F')), 15, "F")
    testing.expect_none(t, hex.digit_value(cast[u8]('G')), "G isn't")
    return .Ok
}
