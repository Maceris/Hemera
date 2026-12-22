/*
 * Imports every package in std, so a build with --generate-all generates every function base and
 * std declare, used or not, for whichever target it's built for, with every generic instantiated by
 * generics_sweep. main does nothing else.
 */
package everything

import base64 from "std:encoding/base64"
import binary from "std:encoding/binary"
import c_string from "std:c_string"
import generics_sweep from "../generics_sweep"
import concurrency from "std:concurrency"
import containers from "std:containers"
import growable from "std:containers/growable"
import fiber from "std:fiber"
import hashing from "std:hashing"
import hex from "std:encoding/hex"
import json from "std:encoding/json"
import kdl from "std:encoding/kdl"
import io from "std:io"
import logger from "std:logger"
import memory from "std:memory"
import mmio from "std:memory/mmio"
import os from "std:os"
import png from "std:encoding/png"
import random from "std:random"
import reflection from "std:reflection"
import slices from "std:slices"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import tiers from "std:tiers"
import time from "std:time"
import zlib from "std:encoding/zlib"

main :: fn() -> int {
    return 42
}
