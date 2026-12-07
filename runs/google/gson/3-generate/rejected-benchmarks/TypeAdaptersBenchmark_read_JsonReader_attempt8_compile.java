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
    JsonReader in = jsonReader(json);
    return TypeAdapters.BIT_SET.read(in);
  }

  @Benchmark
  public Boolean readBoolean() throws IOException {
    String json = "true";
    JsonReader in = jsonReader(json);
    return TypeAdapters.BOOLEAN.read(in);
  }

  @Benchmark
  public Number readByte() throws IOException {
    String json = "123";
    JsonReader in = jsonReader(json);
    return TypeAdapters.BYTE.read(in);
  }

  @Benchmark
  public Number readShort() throws IOException {
    String json = "12345";
    JsonReader in = jsonReader(json);
    return TypeAdapters.SHORT.read(in);
  }

  @Benchmark
  public Number readInteger() throws IOException {
    String json = "123456789";
    JsonReader in = jsonReader(json);
    return TypeAdapters.INTEGER.read(in);
  }

  @Benchmark
  public AtomicInteger readAtomicInteger() throws IOException {
    String json = "123456789";
    JsonReader in = jsonReader(json);
    return TypeAdapters.ATOMIC_INTEGER.read(in);
  }

  @Benchmark
  public AtomicLong readAtomicLong() throws IOException {
    String json = "1234567890123456789";
    JsonReader in = jsonReader(json);
    return TypeAdapters.atomicLongAdapter(TypeAdapters.LONG).read(in);
  }

  @Benchmark
  public AtomicBoolean readAtomicBoolean() throws IOException {
    String json = "true";
    JsonReader in = jsonReader(json);
    return TypeAdapters.ATOMIC_BOOLEAN.read(in);
  }

  @Benchmark
  public AtomicIntegerArray readAtomicIntegerArray() throws IOException {
    String json = "[1,2,3,4,5]";
    JsonReader in = jsonReader(json);
    return TypeAdapters.ATOMIC_INTEGER_ARRAY.read(in);
  }

  @Benchmark
  public AtomicLongArray readAtomicLongArray() throws IOException {
    String json = "[1,2,3,4,5]";
    JsonReader in = jsonReader(json);
    return TypeAdapters.atomicLongArrayAdapter(TypeAdapters.LONG).read(in);
  }

  @Benchmark
  public Number readLong() throws IOException {
    String json = "1234567890123456789";
    JsonReader in = jsonReader(json);
    return TypeAdapters.LONG.read(in);
  }

  @Benchmark
  public Number readLongAsString() throws IOException {
    String json = "\"1234567890123456789\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.LONG_AS_STRING.read(in);
  }

  @Benchmark
  public Number readFloat() throws IOException {
    String json = "123.456";
    JsonReader in = jsonReader(json);
    return TypeAdapters.FLOAT.read(in);
  }

  @Benchmark
  public Number readFloatStrict() throws IOException {
    String json = "123.456";
    JsonReader in = jsonReader(json);
    return TypeAdapters.FLOAT_STRICT.read(in);
  }

  @Benchmark
  public Number readDouble() throws IOException {
    String json = "123.456789";
    JsonReader in = jsonReader(json);
    return TypeAdapters.DOUBLE.read(in);
  }

  @Benchmark
  public Number readDoubleStrict() throws IOException {
    String json = "123.456789";
    JsonReader in = jsonReader(json);
    return TypeAdapters.DOUBLE_STRICT.read(in);
  }

  @Benchmark
  public Character readCharacter() throws IOException {
    String json = "\"a\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.CHARACTER.read(in);
  }

  @Benchmark
  public String readString() throws IOException {
    String json = "\"hello world\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.STRING.read(in);
  }

  @Benchmark
  public BigDecimal readBigDecimal() throws IOException {
    String json = "\"12345.6789\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.BIG_DECIMAL.read(in);
  }

  @Benchmark
  public BigInteger readBigInteger() throws IOException {
    String json = "\"12345678901234567890\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.BIG_INTEGER.read(in);
  }

  @Benchmark
  public LazilyParsedNumber readLazilyParsedNumber() throws IOException {
    String json = "\"1234567890.123456789\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.LAZILY_PARSED_NUMBER.read(in);
  }

  @Benchmark
  public StringBuilder readStringBuilder() throws IOException {
    String json = "\"string builder content\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.STRING_BUILDER.read(in);
  }

  @Benchmark
  public StringBuffer readStringBuffer() throws IOException {
    String json = "\"string buffer content\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.STRING_BUFFER.read(in);
  }

  @Benchmark
  public URL readURL() throws IOException {
    String json = "\"http://example.com\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.URL.read(in);
  }

  @Benchmark
  public URI readURI() throws IOException {
    String json = "\"http://example.com/path\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.URI.read(in);
  }

  @Benchmark
  public InetAddress readInetAddress() throws IOException {
    String json = "\"127.0.0.1\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.INET_ADDRESS.read(in);
  }

  @Benchmark
  public UUID readUUID() throws IOException {
    String json = "\"123e4567-e89b-12d3-a456-426614174000\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.UUID.read(in);
  }

  @Benchmark
  public Currency readCurrency() throws IOException {
    String json = "\"USD\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.CURRENCY.read(in);
  }

  @Benchmark
  public Calendar readCalendar() throws IOException {
    String json = "{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":10,\"minute\":30,\"second\":45}";
    JsonReader in = jsonReader(json);
    return TypeAdapters.CALENDAR.read(in);
  }

  @Benchmark
  public Locale readLocale() throws IOException {
    String json = "\"en_US\"";
    JsonReader in = jsonReader(json);
    return TypeAdapters.LOCALE.read(in);
  }
}
