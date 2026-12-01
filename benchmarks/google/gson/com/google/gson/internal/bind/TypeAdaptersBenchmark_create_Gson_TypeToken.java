package com.google.gson.internal.bind;

import com.google.gson.Gson;
import com.google.gson.reflect.TypeToken;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.BenchmarkMode;
import org.openjdk.jmh.annotations.Fork;
import org.openjdk.jmh.annotations.Measurement;
import org.openjdk.jmh.annotations.Mode;
import org.openjdk.jmh.annotations.OutputTimeUnit;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.Setup;
import org.openjdk.jmh.annotations.State;
import org.openjdk.jmh.annotations.Warmup;

import java.util.concurrent.TimeUnit;
import org.openjdk.jmh.runner.Runner;
import org.openjdk.jmh.runner.RunnerException;
import org.openjdk.jmh.runner.options.Options;
import org.openjdk.jmh.runner.options.OptionsBuilder;

@BenchmarkMode(Mode.Throughput)
@OutputTimeUnit(TimeUnit.MILLISECONDS)
@Warmup(iterations = 3)
@Measurement(iterations = 5)
@Fork(1)
@State(Scope.Thread)
public class TypeAdaptersBenchmark_create_Gson_TypeToken {

  private Gson gson;

  private TypeToken<?> classTypeToken;
  private TypeToken<?> bitSetTypeToken;
  private TypeToken<?> booleanTypeToken;
  private TypeToken<?> byteTypeToken;
  private TypeToken<?> shortTypeToken;
  private TypeToken<?> integerTypeToken;
  private TypeToken<?> atomicIntegerTypeToken;
  private TypeToken<?> atomicBooleanTypeToken;
  private TypeToken<?> atomicIntegerArrayTypeToken;
  private TypeToken<?> longTypeToken;
  private TypeToken<?> floatTypeToken;
  private TypeToken<?> doubleTypeToken;
  private TypeToken<?> characterTypeToken;
  private TypeToken<?> stringTypeToken;
  private TypeToken<?> bigDecimalTypeToken;
  private TypeToken<?> bigIntegerTypeToken;
  private TypeToken<?> lazilyParsedNumberTypeToken;
  private TypeToken<?> stringBuilderTypeToken;
  private TypeToken<?> stringBufferTypeToken;
  private TypeToken<?> urlTypeToken;
  private TypeToken<?> uriTypeToken;
  private TypeToken<?> inetAddressTypeToken;
  private TypeToken<?> uuidTypeToken;
  private TypeToken<?> currencyTypeToken;
  private TypeToken<?> calendarTypeToken;
  private TypeToken<?> localeTypeToken;
  private TypeToken<?> jsonElementTypeToken;

  @Setup
  public void setup() {
    gson = new Gson();

    classTypeToken = TypeToken.get(Class.class);
    bitSetTypeToken = TypeToken.get(java.util.BitSet.class);
    booleanTypeToken = TypeToken.get(Boolean.class);
    byteTypeToken = TypeToken.get(Byte.class);
    shortTypeToken = TypeToken.get(Short.class);
    integerTypeToken = TypeToken.get(Integer.class);
    atomicIntegerTypeToken = TypeToken.get(java.util.concurrent.atomic.AtomicInteger.class);
    atomicBooleanTypeToken = TypeToken.get(java.util.concurrent.atomic.AtomicBoolean.class);
    atomicIntegerArrayTypeToken = TypeToken.get(java.util.concurrent.atomic.AtomicIntegerArray.class);
    longTypeToken = TypeToken.get(Long.class);
    floatTypeToken = TypeToken.get(Float.class);
    doubleTypeToken = TypeToken.get(Double.class);
    characterTypeToken = TypeToken.get(Character.class);
    stringTypeToken = TypeToken.get(String.class);
    bigDecimalTypeToken = TypeToken.get(java.math.BigDecimal.class);
    bigIntegerTypeToken = TypeToken.get(java.math.BigInteger.class);
    lazilyParsedNumberTypeToken = TypeToken.get(com.google.gson.internal.LazilyParsedNumber.class);
    stringBuilderTypeToken = TypeToken.get(StringBuilder.class);
    stringBufferTypeToken = TypeToken.get(StringBuffer.class);
    urlTypeToken = TypeToken.get(java.net.URL.class);
    uriTypeToken = TypeToken.get(java.net.URI.class);
    inetAddressTypeToken = TypeToken.get(java.net.InetAddress.class);
    uuidTypeToken = TypeToken.get(java.util.UUID.class);
    currencyTypeToken = TypeToken.get(java.util.Currency.class);
    calendarTypeToken = TypeToken.get(java.util.Calendar.class);
    localeTypeToken = TypeToken.get(java.util.Locale.class);
    jsonElementTypeToken = TypeToken.get(com.google.gson.JsonElement.class);
  }

  @Benchmark
  public Object createClassFactory() {
    return TypeAdapters.CLASS_FACTORY.create(gson, classTypeToken);
  }

  @Benchmark
  public Object createBitSetFactory() {
    return TypeAdapters.BIT_SET_FACTORY.create(gson, bitSetTypeToken);
  }

  @Benchmark
  public Object createBooleanFactory() {
    return TypeAdapters.BOOLEAN_FACTORY.create(gson, booleanTypeToken);
  }

  @Benchmark
  public Object createByteFactory() {
    return TypeAdapters.BYTE_FACTORY.create(gson, byteTypeToken);
  }

  @Benchmark
  public Object createShortFactory() {
    return TypeAdapters.SHORT_FACTORY.create(gson, shortTypeToken);
  }

  @Benchmark
  public Object createIntegerFactory() {
    return TypeAdapters.INTEGER_FACTORY.create(gson, integerTypeToken);
  }

  @Benchmark
  public Object createAtomicIntegerFactory() {
    return TypeAdapters.ATOMIC_INTEGER_FACTORY.create(gson, atomicIntegerTypeToken);
  }

  @Benchmark
  public Object createAtomicBooleanFactory() {
    return TypeAdapters.ATOMIC_BOOLEAN_FACTORY.create(gson, atomicBooleanTypeToken);
  }

  @Benchmark
  public Object createAtomicIntegerArrayFactory() {
    return TypeAdapters.ATOMIC_INTEGER_ARRAY_FACTORY.create(gson, atomicIntegerArrayTypeToken);
  }

  @Benchmark
  public Object createCurrencyFactory() {
    return TypeAdapters.CURRENCY_FACTORY.create(gson, currencyTypeToken);
  }

  @Benchmark
  public Object createCalendarFactory() {
    return TypeAdapters.CALENDAR_FACTORY.create(gson, calendarTypeToken);
  }

  @Benchmark
  public Object createCharacterFactory() {
    return TypeAdapters.CHARACTER_FACTORY.create(gson, characterTypeToken);
  }

  @Benchmark
  public Object createBigDecimalFactory() {
    return TypeAdapters.BIG_DECIMAL_FACTORY.create(gson, bigDecimalTypeToken);
  }

  @Benchmark
  public Object createBigIntegerFactory() {
    return TypeAdapters.BIG_INTEGER_FACTORY.create(gson, bigIntegerTypeToken);
  }

  @Benchmark
  public Object createLazilyParsedNumberFactory() {
    return TypeAdapters.LAZILY_PARSED_NUMBER_FACTORY.create(gson, lazilyParsedNumberTypeToken);
  }

  @Benchmark
  public Object createStringFactory() {
    return TypeAdapters.STRING_FACTORY.create(gson, stringTypeToken);
  }

  @Benchmark
  public Object createStringBuilderFactory() {
    return TypeAdapters.STRING_BUILDER_FACTORY.create(gson, stringBuilderTypeToken);
  }

  @Benchmark
  public Object createStringBufferFactory() {
    return TypeAdapters.STRING_BUFFER_FACTORY.create(gson, stringBufferTypeToken);
  }

  @Benchmark
  public Object createUrlFactory() {
    return TypeAdapters.URL_FACTORY.create(gson, urlTypeToken);
  }

  @Benchmark
  public Object createUriFactory() {
    return TypeAdapters.URI_FACTORY.create(gson, uriTypeToken);
  }

  @Benchmark
  public Object createInetAddressFactory() {
    return TypeAdapters.INET_ADDRESS_FACTORY.create(gson, inetAddressTypeToken);
  }

  @Benchmark
  public Object createUuidFactory() {
    return TypeAdapters.UUID_FACTORY.create(gson, uuidTypeToken);
  }

  @Benchmark
  public Object createLocaleFactory() {
    return TypeAdapters.LOCALE_FACTORY.create(gson, localeTypeToken);
  }

  @Benchmark
  public Object createJsonElementFactory() {
    return TypeAdapters.JSON_ELEMENT_FACTORY.create(gson, jsonElementTypeToken);
  }
}
