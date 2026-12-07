package com.google.gson.internal.bind;

import com.google.gson.internal.LazilyParsedNumber;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

import java.io.IOException;
import java.io.StringReader;
import java.math.BigDecimal;
import java.math.BigInteger;
import java.net.InetAddress;
import java.net.URI;
import java.net.URL;
import java.util.BitSet;
import java.util.Calendar;
import java.util.Currency;
import java.util.Locale;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicIntegerArray;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicLongArray;
import org.openjdk.jmh.runner.Runner;
import org.openjdk.jmh.runner.RunnerException;
import org.openjdk.jmh.runner.options.Options;
import org.openjdk.jmh.runner.options.OptionsBuilder;

@State(Scope.Thread)
public class TypeAdaptersBenchmark_read_JsonReader {

  private JsonReader jsonReader(String json) {
    return new JsonReader(new StringReader(json));
  }

  @Benchmark
  public BitSet readBitSet() throws IOException {
    String json = "[1,0,1,1,0,0,1]";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.BIT_SET.read(reader);
  }

  @Benchmark
  public Boolean readBoolean() throws IOException {
    String json = "true";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.BOOLEAN.read(reader);
  }

  @Benchmark
  public Number readByte() throws IOException {
    String json = "127";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.BYTE.read(reader);
  }

  @Benchmark
  public Number readShort() throws IOException {
    String json = "32767";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.SHORT.read(reader);
  }

  @Benchmark
  public Number readInteger() throws IOException {
    String json = "2147483647";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.INTEGER.read(reader);
  }

  @Benchmark
  public AtomicInteger readAtomicInteger() throws IOException {
    String json = "12345";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.ATOMIC_INTEGER.read(reader);
  }

  @Benchmark
  public AtomicLong readAtomicLong() throws IOException {
    String json = "1234567890123";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.atomicLongAdapter(TypeAdapters.LONG).read(reader);
  }

  @Benchmark
  public AtomicBoolean readAtomicBoolean() throws IOException {
    String json = "true";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.ATOMIC_BOOLEAN.read(reader);
  }

  @Benchmark
  public AtomicIntegerArray readAtomicIntegerArray() throws IOException {
    String json = "[1,2,3,4,5]";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.ATOMIC_INTEGER_ARRAY.read(reader);
  }

  @Benchmark
  public AtomicLongArray readAtomicLongArray() throws IOException {
    String json = "[1,2,3,4,5]";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.atomicLongArrayAdapter(TypeAdapters.LONG).read(reader);
  }

  @Benchmark
  public Number readLong() throws IOException {
    String json = "9223372036854775807";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.LONG.read(reader);
  }

  @Benchmark
  public Number readLongAsString() throws IOException {
    String json = "\"9223372036854775807\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.LONG_AS_STRING.read(reader);
  }

  @Benchmark
  public Number readFloat() throws IOException {
    String json = "3.14";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.FLOAT.read(reader);
  }

  @Benchmark
  public Number readFloatStrict() throws IOException {
    String json = "3.14";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.FLOAT_STRICT.read(reader);
  }

  @Benchmark
  public Number readDouble() throws IOException {
    String json = "3.141592653589793";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.DOUBLE.read(reader);
  }

  @Benchmark
  public Number readDoubleStrict() throws IOException {
    String json = "3.141592653589793";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.DOUBLE_STRICT.read(reader);
  }

  @Benchmark
  public Character readCharacter() throws IOException {
    String json = "\"a\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.CHARACTER.read(reader);
  }

  @Benchmark
  public String readString() throws IOException {
    String json = "\"hello world\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.STRING.read(reader);
  }

  @Benchmark
  public BigDecimal readBigDecimal() throws IOException {
    String json = "\"12345.6789\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.BIG_DECIMAL.read(reader);
  }

  @Benchmark
  public BigInteger readBigInteger() throws IOException {
    String json = "\"12345678901234567890\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.BIG_INTEGER.read(reader);
  }

  @Benchmark
  public LazilyParsedNumber readLazilyParsedNumber() throws IOException {
    String json = "\"12345.6789\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.LAZILY_PARSED_NUMBER.read(reader);
  }

  @Benchmark
  public StringBuilder readStringBuilder() throws IOException {
    String json = "\"string builder\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.STRING_BUILDER.read(reader);
  }

  @Benchmark
  public StringBuffer readStringBuffer() throws IOException {
    String json = "\"string buffer\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.STRING_BUFFER.read(reader);
  }

  @Benchmark
  public URL readURL() throws IOException {
    String json = "\"http://example.com\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.URL.read(reader);
  }

  @Benchmark
  public URI readURI() throws IOException {
    String json = "\"http://example.com\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.URI.read(reader);
  }

  @Benchmark
  public InetAddress readInetAddress() throws IOException {
    String json = "\"127.0.0.1\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.INET_ADDRESS.read(reader);
  }

  @Benchmark
  public UUID readUUID() throws IOException {
    String json = "\"123e4567-e89b-12d3-a456-426614174000\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.UUID.read(reader);
  }

  @Benchmark
  public Currency readCurrency() throws IOException {
    String json = "\"USD\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.CURRENCY.read(reader);
  }

  @Benchmark
  public Calendar readCalendar() throws IOException {
    String json = "{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":10,\"minute\":30,\"second\":45}";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.CALENDAR.read(reader);
  }

  @Benchmark
  public Locale readLocale() throws IOException {
    String json = "\"en_US\"";
    JsonReader reader = jsonReader(json);
    return TypeAdapters.LOCALE.read(reader);
  }
}
