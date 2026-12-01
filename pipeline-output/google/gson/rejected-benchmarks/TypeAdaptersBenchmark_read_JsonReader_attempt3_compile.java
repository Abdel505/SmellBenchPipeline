package com.google.gson.internal.bind;

import com.google.gson.internal.LazilyParsedNumber;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.Setup;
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

  private JsonReader jsonReader;

  private String jsonBoolean = "true";
  private String jsonBooleanString = "\"true\"";
  private String jsonByte = "123";
  private String jsonShort = "12345";
  private String jsonInteger = "123456789";
  private String jsonAtomicInteger = "123456789";
  private String jsonAtomicLong = "1234567890123";
  private String jsonAtomicBoolean = "true";
  private String jsonAtomicIntegerArray = "[1,2,3,4,5]";
  private String jsonAtomicLongArray = "[1234567890123,1234567890124]";
  private String jsonLong = "1234567890123";
  private String jsonLongAsString = "\"1234567890123\"";
  private String jsonFloat = "123.456";
  private String jsonFloatStrict = "123.456";
  private String jsonDouble = "123.456789";
  private String jsonDoubleStrict = "123.456789";
  private String jsonCharacter = "\"A\"";
  private String jsonString = "\"Hello, World!\"";
  private String jsonBigDecimal = "\"1234567890.123456789\"";
  private String jsonBigInteger = "\"12345678901234567890\"";
  private String jsonLazilyParsedNumber = "\"1234567890.123456789\"";
  private String jsonStringBuilder = "\"Hello, StringBuilder!\"";
  private String jsonStringBuffer = "\"Hello, StringBuffer!\"";
  private String jsonURL = "\"http://example.com\"";
  private String jsonURI = "\"http://example.com\"";
  private String jsonInetAddress = "\"127.0.0.1\"";
  private String jsonUUID = "\"123e4567-e89b-12d3-a456-426614174000\"";
  private String jsonCurrency = "\"USD\"";
  private String jsonCalendar = "{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":10,\"minute\":30,\"second\":45}";
  private String jsonLocale = "\"en_US\"";
  private String jsonBitSet = "[1,0,1,1,0]";

  private JsonReader newReader(String json) {
    return new JsonReader(new StringReader(json));
  }

  @Benchmark
  public Boolean readBoolean() throws IOException {
    jsonReader = newReader(jsonBoolean);
    return TypeAdapters.BOOLEAN.read(jsonReader);
  }

  @Benchmark
  public Boolean readBooleanAsString() throws IOException {
    jsonReader = newReader(jsonBooleanString);
    return TypeAdapters.BOOLEAN_AS_STRING.read(jsonReader);
  }

  @Benchmark
  public Number readByte() throws IOException {
    jsonReader = newReader(jsonByte);
    return TypeAdapters.BYTE.read(jsonReader);
  }

  @Benchmark
  public Number readShort() throws IOException {
    jsonReader = newReader(jsonShort);
    return TypeAdapters.SHORT.read(jsonReader);
  }

  @Benchmark
  public Number readInteger() throws IOException {
    jsonReader = newReader(jsonInteger);
    return TypeAdapters.INTEGER.read(jsonReader);
  }

  @Benchmark
  public AtomicInteger readAtomicInteger() throws IOException {
    jsonReader = newReader(jsonAtomicInteger);
    return TypeAdapters.ATOMIC_INTEGER.read(jsonReader);
  }

  @Benchmark
  public AtomicLong readAtomicLong() throws IOException {
    jsonReader = newReader(jsonAtomicLong);
    return TypeAdapters.atomicLongAdapter(TypeAdapters.LONG).read(jsonReader);
  }

  @Benchmark
  public AtomicBoolean readAtomicBoolean() throws IOException {
    jsonReader = newReader(jsonAtomicBoolean);
    return TypeAdapters.ATOMIC_BOOLEAN.read(jsonReader);
  }

  @Benchmark
  public AtomicIntegerArray readAtomicIntegerArray() throws IOException {
    jsonReader = newReader(jsonAtomicIntegerArray);
    return TypeAdapters.ATOMIC_INTEGER_ARRAY.read(jsonReader);
  }

  @Benchmark
  public AtomicLongArray readAtomicLongArray() throws IOException {
    jsonReader = newReader(jsonAtomicLongArray);
    return TypeAdapters.atomicLongArrayAdapter(TypeAdapters.LONG).read(jsonReader);
  }

  @Benchmark
  public Number readLong() throws IOException {
    jsonReader = newReader(jsonLong);
    return TypeAdapters.LONG.read(jsonReader);
  }

  @Benchmark
  public Number readLongAsString() throws IOException {
    jsonReader = newReader(jsonLongAsString);
    return TypeAdapters.LONG_AS_STRING.read(jsonReader);
  }

  @Benchmark
  public Number readFloat() throws IOException {
    jsonReader = newReader(jsonFloat);
    return TypeAdapters.FLOAT.read(jsonReader);
  }

  @Benchmark
  public Number readFloatStrict() throws IOException {
    jsonReader = newReader(jsonFloatStrict);
    return TypeAdapters.FLOAT_STRICT.read(jsonReader);
  }

  @Benchmark
  public Number readDouble() throws IOException {
    jsonReader = newReader(jsonDouble);
    return TypeAdapters.DOUBLE.read(jsonReader);
  }

  @Benchmark
  public Number readDoubleStrict() throws IOException {
    jsonReader = newReader(jsonDoubleStrict);
    return TypeAdapters.DOUBLE_STRICT.read(jsonReader);
  }

  @Benchmark
  public Character readCharacter() throws IOException {
    jsonReader = newReader(jsonCharacter);
    return TypeAdapters.CHARACTER.read(jsonReader);
  }

  @Benchmark
  public String readString() throws IOException {
    jsonReader = newReader(jsonString);
    return TypeAdapters.STRING.read(jsonReader);
  }

  @Benchmark
  public BigDecimal readBigDecimal() throws IOException {
    jsonReader = newReader(jsonBigDecimal);
    return TypeAdapters.BIG_DECIMAL.read(jsonReader);
  }

  @Benchmark
  public BigInteger readBigInteger() throws IOException {
    jsonReader = newReader(jsonBigInteger);
    return TypeAdapters.BIG_INTEGER.read(jsonReader);
  }

  @Benchmark
  public LazilyParsedNumber readLazilyParsedNumber() throws IOException {
    jsonReader = newReader(jsonLazilyParsedNumber);
    return TypeAdapters.LAZILY_PARSED_NUMBER.read(jsonReader);
  }

  @Benchmark
  public StringBuilder readStringBuilder() throws IOException {
    jsonReader = newReader(jsonStringBuilder);
    return TypeAdapters.STRING_BUILDER.read(jsonReader);
  }

  @Benchmark
  public StringBuffer readStringBuffer() throws IOException {
    jsonReader = newReader(jsonStringBuffer);
    return TypeAdapters.STRING_BUFFER.read(jsonReader);
  }

  @Benchmark
  public URL readURL() throws IOException {
    jsonReader = newReader(jsonURL);
    return TypeAdapters.URL.read(jsonReader);
  }

  @Benchmark
  public URI readURI() throws IOException {
    jsonReader = newReader(jsonURI);
    return TypeAdapters.URI.read(jsonReader);
  }

  @Benchmark
  public InetAddress readInetAddress() throws IOException {
    jsonReader = newReader(jsonInetAddress);
    return TypeAdapters.INET_ADDRESS.read(jsonReader);
  }

  @Benchmark
  public UUID readUUID() throws IOException {
    jsonReader = newReader(jsonUUID);
    return TypeAdapters.UUID.read(jsonReader);
  }

  @Benchmark
  public Currency readCurrency() throws IOException {
    jsonReader = newReader(jsonCurrency);
    return TypeAdapters.CURRENCY.read(jsonReader);
  }

  @Benchmark
  public Calendar readCalendar() throws IOException {
    jsonReader = newReader(jsonCalendar);
    return TypeAdapters.CALENDAR.read(jsonReader);
  }

  @Benchmark
  public Locale readLocale() throws IOException {
    jsonReader = newReader(jsonLocale);
    return TypeAdapters.LOCALE.read(jsonReader);
  }

  @Benchmark
  public BitSet readBitSet() throws IOException {
    jsonReader = newReader(jsonBitSet);
    return TypeAdapters.BIT_SET.read(jsonReader);
  }
}
