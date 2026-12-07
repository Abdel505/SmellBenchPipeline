package com.google.gson.internal.bind;

import com.google.gson.internal.LazilyParsedNumber;
import com.google.gson.stream.JsonReader;
import org.openjdk.jmh.annotations.*;
import java.io.IOException;
import java.io.StringReader;
import java.util.BitSet;
import java.util.Locale;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import java.math.BigDecimal;
import java.math.BigInteger;
import java.net.InetAddress;
import java.net.URI;
import java.net.URL;
import java.util.Calendar;
import java.util.Currency;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicIntegerArray;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicLongArray;
import org.openjdk.jmh.runner.Runner;
import org.openjdk.jmh.runner.RunnerException;
import org.openjdk.jmh.runner.options.Options;
import org.openjdk.jmh.runner.options.OptionsBuilder;

@BenchmarkMode(Mode.Throughput)
@OutputTimeUnit(TimeUnit.MILLISECONDS)
@State(Scope.Thread)
public class TypeAdaptersBenchmark_read_JsonReader {

  private JsonReader jsonReader;

  @Benchmark
  public BitSet readBitSet() throws IOException {
    String json = "[1,0,1,1,0,0,1]";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.BIT_SET.read(jsonReader);
  }

  @Benchmark
  public Boolean readBoolean() throws IOException {
    String json = "true";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.BOOLEAN.read(jsonReader);
  }

  @Benchmark
  public Number readByte() throws IOException {
    String json = "123";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.BYTE.read(jsonReader);
  }

  @Benchmark
  public Number readShort() throws IOException {
    String json = "12345";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.SHORT.read(jsonReader);
  }

  @Benchmark
  public Number readInteger() throws IOException {
    String json = "123456789";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.INTEGER.read(jsonReader);
  }

  @Benchmark
  public AtomicInteger readAtomicInteger() throws IOException {
    String json = "123456789";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.ATOMIC_INTEGER.read(jsonReader);
  }

  @Benchmark
  public Number readLong() throws IOException {
    String json = "1234567890123";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.LONG.read(jsonReader);
  }

  @Benchmark
  public Number readLongAsString() throws IOException {
    String json = "\"1234567890123\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.LONG_AS_STRING.read(jsonReader);
  }

  @Benchmark
  public Number readFloat() throws IOException {
    String json = "123.456";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.FLOAT.read(jsonReader);
  }

  @Benchmark
  public Number readDouble() throws IOException {
    String json = "123.456789";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.DOUBLE.read(jsonReader);
  }

  @Benchmark
  public Character readCharacter() throws IOException {
    String json = "\"a\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.CHARACTER.read(jsonReader);
  }

  @Benchmark
  public String readString() throws IOException {
    String json = "\"hello world\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.STRING.read(jsonReader);
  }

  @Benchmark
  public BigDecimal readBigDecimal() throws IOException {
    String json = "\"12345.6789\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.BIG_DECIMAL.read(jsonReader);
  }

  @Benchmark
  public BigInteger readBigInteger() throws IOException {
    String json = "\"12345678901234567890\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.BIG_INTEGER.read(jsonReader);
  }

  @Benchmark
  public LazilyParsedNumber readLazilyParsedNumber() throws IOException {
    String json = "\"1234567890.123456789\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.LAZILY_PARSED_NUMBER.read(jsonReader);
  }

  @Benchmark
  public StringBuilder readStringBuilder() throws IOException {
    String json = "\"string builder content\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.STRING_BUILDER.read(jsonReader);
  }

  @Benchmark
  public StringBuffer readStringBuffer() throws IOException {
    String json = "\"string buffer content\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.STRING_BUFFER.read(jsonReader);
  }

  @Benchmark
  public URL readURL() throws IOException {
    String json = "\"http://example.com\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.URL.read(jsonReader);
  }

  @Benchmark
  public URI readURI() throws IOException {
    String json = "\"http://example.com/path\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.URI.read(jsonReader);
  }

  @Benchmark
  public InetAddress readInetAddress() throws IOException {
    String json = "\"127.0.0.1\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.INET_ADDRESS.read(jsonReader);
  }

  @Benchmark
  public UUID readUUID() throws IOException {
    String json = "\"123e4567-e89b-12d3-a456-426614174000\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.UUID.read(jsonReader);
  }

  @Benchmark
  public Currency readCurrency() throws IOException {
    String json = "\"USD\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.CURRENCY.read(jsonReader);
  }

  @Benchmark
  public Calendar readCalendar() throws IOException {
    String json = "{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":10,\"minute\":30,\"second\":45}";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.CALENDAR.read(jsonReader);
  }

  @Benchmark
  public Locale readLocale() throws IOException {
    String json = "\"en_US\"";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.LOCALE.read(jsonReader);
  }

  @Benchmark
  public AtomicBoolean readAtomicBoolean() throws IOException {
    String json = "true";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.ATOMIC_BOOLEAN.read(jsonReader);
  }

  @Benchmark
  public AtomicIntegerArray readAtomicIntegerArray() throws IOException {
    String json = "[1,2,3,4,5]";
    jsonReader = new JsonReader(new StringReader(json));
    return TypeAdapters.ATOMIC_INTEGER_ARRAY.read(jsonReader);
  }

  @Benchmark
  public AtomicLong readAtomicLong() throws IOException {
    String json = "1234567890123";
    jsonReader = new JsonReader(new StringReader(json));
    TypeAdapters.TypeAdapter<Number> longAdapter = TypeAdapters.LONG;
    return TypeAdapters.atomicLongAdapter(longAdapter).read(jsonReader);
  }

  @Benchmark
  public AtomicLongArray readAtomicLongArray() throws IOException {
    String json = "[1234567890123,2345678901234,3456789012345]";
    jsonReader = new JsonReader(new StringReader(json));
    TypeAdapters.TypeAdapter<Number> longAdapter = TypeAdapters.LONG;
    return TypeAdapters.atomicLongArrayAdapter(longAdapter).read(jsonReader);
  }
}
